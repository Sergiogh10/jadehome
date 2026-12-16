import type { Db, Viewer } from "../db/types.js";
import { peticionNoValida, prohibido } from "../lib/errors.js";
import { uuidv7 } from "../lib/uuid.js";
import * as auth from "../repos/auth-repo.js";
import * as repo from "../repos/compra-repo.js";
import * as sync from "../repos/sync-repo.js";
import { reponerSiHaceFalta } from "../sync/despensa.js";

export interface ConfirmarCompra {
  /** Lo genera la app: repetir la petición con el mismo id devuelve el mismo resultado (reintentos sin duplicar). */
  purchaseId: string;
  listId: string;
  storeId?: string | null | undefined;
  /** Día de la compra (YYYY-MM-DD). */
  date: string;
  /** Si no se da, se estima con los precios de los artículos. */
  totalCents?: number | null | undefined;
  paidScope: "family" | "personal";
  locationId?: string | null | undefined;
}

export interface ResultadoCompra {
  purchaseId: string;
  totalCents: number;
  itemCount: number;
  alreadyConfirmed: boolean;
}

const UBICACION_POR_DEFECTO = { name: "Despensa", icon: "cabinet" };

export function crearServicioCompra({ db, ahora = () => new Date() }: { db: Db; ahora?: () => Date }) {
  /**
   * `confirm_purchase` (docs/DATA_MODEL.md §6): en una sola transacción marca la compra, suma lo comprado a la despensa,
   * retira los artículos de la lista y guarda el total. El gasto vive solo en `purchases` hasta la Fase 5.
   */
  async function confirmar(viewer: Viewer, e: ConfirmarCompra): Promise<ResultadoCompra> {
    return db.transaction(async (tx) => {
      await auth.bloquearFamilia(tx, viewer.familyId);
      const previa = await repo.compraPorId(tx, viewer.familyId, e.purchaseId);
      if (previa) {
        // Una compra personal de otra persona no se revela: se trata como un id ocupado.
        if (previa.scope === "personal" && previa.ownerId !== viewer.userId) throw prohibido();
        return { purchaseId: previa.id, totalCents: previa.totalCents, itemCount: previa.itemCount, alreadyConfirmed: true };
      }
      const lista = await repo.listaDeFamilia(tx, viewer.familyId, e.listId);
      if (!lista) throw prohibido();
      if (e.storeId && !(await repo.tiendaDeFamilia(tx, viewer.familyId, e.storeId))) throw prohibido();
      const comprados = await repo.articulosComprados(tx, viewer.familyId, lista.id);
      if (comprados.length === 0) throw peticionNoValida("No hay nada marcado como comprado en la lista.");

      const t = ahora();
      let ubicacion = e.locationId ? await repo.ubicacionDeFamilia(tx, viewer.familyId, e.locationId) : await repo.primeraUbicacion(tx, viewer.familyId);
      if (e.locationId && !ubicacion) throw prohibido();
      if (!ubicacion) {
        const id = uuidv7();
        await repo.insertarUbicacion(tx, {
          id, familyId: viewer.familyId, ownerId: viewer.userId, scope: "family", version: 1, serverSeq: await sync.siguienteSeq(tx),
          createdAt: t, updatedAt: t, ...UBICACION_POR_DEFECTO, position: 0,
        });
        ubicacion = await repo.ubicacionDeFamilia(tx, viewer.familyId, id);
        if (!ubicacion) throw new Error("No se pudo crear la ubicación por defecto.");
      }

      let estimado = 0;
      for (const a of comprados) {
        const cantidad = a.quantity ?? 1;
        estimado += (a.priceCents ?? 0) * Math.max(1, Math.ceil(cantidad));

        // Lo que no estaba en el catálogo entra como producto nuevo, para poder seguirlo en la despensa.
        let producto = a.productId ? await repo.productoDeFamilia(tx, viewer.familyId, a.productId) : undefined;
        if (!producto) {
          const id = uuidv7();
          await repo.insertarProducto(tx, {
            id, familyId: viewer.familyId, ownerId: viewer.userId, scope: "family", version: 1, serverSeq: await sync.siguienteSeq(tx),
            createdAt: t, updatedAt: t, name: a.name, brand: null, barcode: null, category: a.category, defaultUnit: a.unit, tracking: "simple",
            minQuantity: null, usualPriceCents: a.priceCents, defaultLocationId: null, autoRestock: false,
          });
          producto = await repo.productoDeFamilia(tx, viewer.familyId, id);
          if (!producto) throw new Error("No se pudo crear el producto.");
        }

        const exacto = producto.tracking === "exact";
        const existente = await repo.articuloDespensaDe(tx, viewer.familyId, producto.id, ubicacion.id);
        let despensaId: string;
        if (existente) {
          despensaId = existente.id;
          await repo.actualizarArticuloDespensa(tx, existente.id, {
            quantity: exacto ? (existente.quantity ?? 0) + cantidad : null,
            level: exacto ? null : "available",
            purchasedOn: e.date,
            version: existente.version + 1,
            serverSeq: await sync.siguienteSeq(tx),
            updatedAt: t,
          });
        } else {
          despensaId = uuidv7();
          await repo.insertarArticuloDespensa(tx, {
            id: despensaId, familyId: viewer.familyId, ownerId: viewer.userId, scope: "family", version: 1, serverSeq: await sync.siguienteSeq(tx),
            createdAt: t, updatedAt: t, productId: producto.id, locationId: ubicacion.id, quantity: exacto ? cantidad : null,
            level: exacto ? null : "available", unit: a.unit ?? producto.defaultUnit, purchasedOn: e.date, expiresOn: null,
          });
        }
        await repo.insertarMovimiento(tx, {
          id: uuidv7(), familyId: viewer.familyId, ownerId: viewer.userId, scope: "family", version: 1, serverSeq: await sync.siguienteSeq(tx),
          createdAt: t, updatedAt: t, pantryItemId: despensaId, delta: cantidad, reason: "purchase", refEntity: "purchases", refId: e.purchaseId,
        });
        // Lo que se acaba de comprar ya no debe quedar pendiente de reponer.
        await reponerSiHaceFalta(tx, viewer, producto.id, exacto ? (existente?.quantity ?? 0) + cantidad : null, "available");
        await repo.retirarArticuloDeLista(tx, a.id, { deletedAt: t, updatedAt: t, version: a.version + 1, serverSeq: await sync.siguienteSeq(tx) });
      }

      const total = e.totalCents ?? estimado;
      await repo.insertarCompra(tx, {
        id: e.purchaseId, familyId: viewer.familyId, ownerId: viewer.userId, scope: e.paidScope, version: 1, serverSeq: await sync.siguienteSeq(tx),
        createdAt: t, updatedAt: t, listId: lista.id, storeId: e.storeId ?? lista.storeId, date: e.date, totalCents: total, itemCount: comprados.length,
      });

      // Solo las compras familiares dejan rastro: una compra personal no se anuncia a nadie.
      if (e.paidScope === "family") {
        const actor = await auth.usuarioPorId(tx, viewer.userId);
        await sync.insertarActividad(tx, {
          id: uuidv7(), familyId: viewer.familyId, actorId: viewer.userId, action: "created", entity: "purchases", entityId: e.purchaseId,
          summary: `${actor?.displayName ?? "Alguien"} ha terminado la compra (${comprados.length} ${comprados.length === 1 ? "producto" : "productos"})`,
          serverSeq: await sync.siguienteSeq(tx),
        });
      }
      return { purchaseId: e.purchaseId, totalCents: total, itemCount: comprados.length, alreadyConfirmed: false };
    });
  }

  return { confirmar };
}

export type ServicioCompra = ReturnType<typeof crearServicioCompra>;
