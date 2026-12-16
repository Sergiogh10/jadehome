import { eq, max } from "drizzle-orm";
import { shoppingItems } from "../db/schema.js";
import type { Db, Viewer } from "../db/types.js";
import { peticionNoValida, prohibido } from "../lib/errors.js";
import { uuidv7 } from "../lib/uuid.js";
import * as auth from "../repos/auth-repo.js";
import * as repo from "../repos/cocina-repo.js";
import * as sync from "../repos/sync-repo.js";
import { reponerSiHaceFalta } from "../sync/despensa.js";

export interface ConsumoDespensa {
  pantryItemId: string;
  /** Seguimiento exacto: cuánto se gasta (ya corregido por la persona). */
  amount?: number | null | undefined;
  /** Seguimiento simple: cómo queda tras cocinar. */
  level?: "available" | "low" | "out" | null | undefined;
}

export interface CocinarComida {
  entryId: string;
  consumption: ConsumoDespensa[];
}

export interface ResultadoCocinar {
  entryId: string;
  alreadyCooked: boolean;
  movements: number;
}

export interface GenerarCompra {
  from: string;
  to: string;
  listId?: string | null | undefined;
}

export interface ResultadoGenerarCompra {
  listId: string;
  added: number;
  updated: number;
  /** Ingredientes que no están enlazados a un producto: no se puede saber si faltan. */
  skipped: number;
}

const DIAS_MAXIMOS = 31;
const MAXIMO_COMPRA = 1_000_000;
const norm = (u: string | null | undefined): string => (u ?? "").trim().toLowerCase();
const redondear = (n: number): number => Math.round(n * 1000) / 1000;

export function crearServicioCocina({ db, ahora = () => new Date() }: { db: Db; ahora?: () => Date }) {
  /**
   * `cook_meal` (docs/DATA_MODEL.md §6): marca la comida como cocinada y descuenta de la despensa **lo que la persona
   * ha confirmado** (la app propone, la persona corrige, el servidor aplica). Atómico e idempotente por comida.
   */
  async function cocinar(viewer: Viewer, e: CocinarComida): Promise<ResultadoCocinar> {
    const vistos = new Set<string>();
    for (const c of e.consumption) {
      if (vistos.has(c.pantryItemId)) throw peticionNoValida("Un mismo producto aparece dos veces.");
      vistos.add(c.pantryItemId);
      if ((c.amount ?? null) === null && !c.level) throw peticionNoValida("Cada producto lleva una cantidad o un nivel.");
    }
    return db.transaction(async (tx) => {
      await auth.bloquearFamilia(tx, viewer.familyId);
      const entrada = await repo.entradaDeFamilia(tx, viewer.familyId, e.entryId);
      if (!entrada) throw prohibido();
      if (entrada.cookedAt) return { entryId: entrada.id, alreadyCooked: true, movements: 0 };

      const t = ahora();
      let movimientos = 0;
      for (const c of e.consumption) {
        const item = await repo.articuloDespensaDeFamilia(tx, viewer.familyId, c.pantryItemId);
        if (!item) throw prohibido();
        let delta = 0;
        let cantidadTras: number | null;
        let nivelTras: "available" | "low" | "out" | null;
        if (item.quantity !== null) {
          // Exacto: nunca baja de cero.
          const gasto = Math.min(Math.max(c.amount ?? 0, 0), item.quantity);
          if (gasto <= 0) continue;
          delta = -redondear(gasto);
          cantidadTras = redondear(item.quantity - gasto);
          nivelTras = null;
        } else {
          if (!c.level || c.level === item.level) continue;
          cantidadTras = null;
          nivelTras = c.level;
        }
        await repo.actualizarArticuloDespensa(tx, item.id, { quantity: cantidadTras, level: nivelTras, version: item.version + 1, serverSeq: await sync.siguienteSeq(tx), updatedAt: t });
        await repo.insertarMovimiento(tx, {
          id: uuidv7(), familyId: viewer.familyId, ownerId: viewer.userId, scope: "family", version: 1, serverSeq: await sync.siguienteSeq(tx),
          createdAt: t, updatedAt: t, pantryItemId: item.id, delta, reason: "cooked", refEntity: "meal_plan_entries", refId: entrada.id,
        });
        movimientos++;
        await reponerSiHaceFalta(tx, viewer, item.productId, cantidadTras, nivelTras);
      }

      await repo.actualizarEntrada(tx, entrada.id, { cookedAt: t, version: entrada.version + 1, serverSeq: await sync.siguienteSeq(tx), updatedAt: t });

      const receta = entrada.recipeId ? await repo.recetaDeFamilia(tx, viewer.familyId, entrada.recipeId) : undefined;
      const actor = await auth.usuarioPorId(tx, viewer.userId);
      await sync.insertarActividad(tx, {
        id: uuidv7(), familyId: viewer.familyId, actorId: viewer.userId, action: "updated", entity: "meal_plan_entries", entityId: entrada.id,
        summary: `${actor?.displayName ?? "Alguien"} ha cocinado «${receta?.name ?? entrada.freeText ?? "una comida"}»`,
        serverSeq: await sync.siguienteSeq(tx),
      });
      return { entryId: entrada.id, alreadyCooked: false, movements: movimientos };
    });
  }

  /**
   * `generate_shopping_from_plan` (docs/DATA_MODEL.md §6): añade a la lista lo que falta para las comidas sin cocinar del
   * rango. Resta lo que hay en la despensa cuando se puede comparar (misma unidad o nivel). Idempotente: repetirlo no
   * duplica ni suma; deja cada artículo en lo que falta.
   */
  async function generarCompra(viewer: Viewer, e: GenerarCompra): Promise<ResultadoGenerarCompra> {
    const dias = (Date.parse(e.to) - Date.parse(e.from)) / 86_400_000;
    if (!(dias >= 0) || dias > DIAS_MAXIMOS) throw peticionNoValida(`El rango debe ir de 0 a ${DIAS_MAXIMOS} días.`);
    return db.transaction(async (tx) => {
      await auth.bloquearFamilia(tx, viewer.familyId);
      const lista = await repo.listaParaCompra(tx, viewer.familyId, e.listId);
      if (!lista) {
        if (e.listId) throw prohibido();
        throw peticionNoValida("No hay ninguna lista de la compra activa.");
      }
      const entradas = await repo.entradasPorCocinar(tx, viewer.familyId, e.from, e.to);
      const recetas = new Map((await repo.recetasPorId(tx, viewer.familyId, [...new Set(entradas.flatMap((x) => (x.recipeId ? [x.recipeId] : [])))])).map((r) => [r.id, r]));
      const ingredientes = await repo.ingredientesDe(tx, viewer.familyId, [...recetas.keys()]);

      // Lo que hace falta por producto y unidad, sumando todas las comidas.
      const necesidades = new Map<string, { productId: string; unit: string | null; cantidad: number }>();
      const sinEnlace = new Set<string>();
      for (const en of entradas) {
        const r = en.recipeId ? recetas.get(en.recipeId) : undefined;
        if (!r) continue;
        const factor = en.servings / Math.max(r.servings, 1);
        for (const i of ingredientes.filter((x) => x.recipeId === r.id && !x.optional)) {
          if (!i.productId) { sinEnlace.add(norm(i.name)); continue; }
          const clave = `${i.productId}|${norm(i.unit)}`;
          const previa = necesidades.get(clave);
          const q = (i.quantity ?? 1) * factor;
          if (previa) previa.cantidad += q;
          else necesidades.set(clave, { productId: i.productId, unit: i.unit, cantidad: q });
        }
      }

      const ids = [...new Set([...necesidades.values()].map((n) => n.productId))];
      const despensa = await repo.despensaDeProductos(tx, viewer.familyId, ids);
      const productos = new Map((await repo.productosPorId(tx, viewer.familyId, ids)).map((p) => [p.id, p]));
      const abiertos = await repo.articulosAbiertos(tx, viewer.familyId, lista.id, ids);
      const [pos] = await tx.select({ m: max(shoppingItems.position) }).from(shoppingItems).where(eq(shoppingItems.listId, lista.id));
      let siguientePosicion = (pos?.m ?? -1) + 1;
      const t = ahora();
      let anadidos = 0;
      let actualizados = 0;

      for (const n of necesidades.values()) {
        const p = productos.get(n.productId);
        if (!p) continue; // producto borrado o de otra familia: no se compra a ciegas
        const propios = despensa.filter((d) => d.productId === n.productId);
        let falta = n.cantidad;
        const exactos = propios.filter((d) => d.quantity !== null);
        if (exactos.length > 0) {
          const mismaUnidad = exactos.filter((d) => norm(d.unit) === norm(n.unit));
          if (mismaUnidad.length === 0) falta = exactos.some((d) => (d.quantity ?? 0) > 0) ? 0 : n.cantidad; // otra unidad: no se inventa la conversión
          else falta = n.cantidad - mismaUnidad.reduce((s, d) => s + (d.quantity ?? 0), 0);
        } else if (propios.some((d) => d.level === "available")) {
          falta = 0;
        }
        falta = Math.min(redondear(falta), MAXIMO_COMPRA); // tope por si alguien manda datos absurdos
        if (falta <= 0) continue;

        const abierto = abiertos.find((a) => a.productId === n.productId);
        if (abierto) {
          if ((abierto.quantity ?? 0) < falta) {
            await repo.actualizarArticuloLista(tx, abierto.id, { quantity: falta, version: abierto.version + 1, serverSeq: await sync.siguienteSeq(tx), updatedAt: t });
            actualizados++;
          }
          continue;
        }
        await repo.insertarArticuloLista(tx, {
          id: uuidv7(), familyId: viewer.familyId, ownerId: viewer.userId, scope: "family", version: 1, serverSeq: await sync.siguienteSeq(tx),
          createdAt: t, updatedAt: t, listId: lista.id, productId: p.id, name: p.name, quantity: falta, unit: n.unit ?? p.defaultUnit, category: p.category,
          notes: null, priceCents: p.usualPriceCents, checkedBy: null, checkedAt: null, position: siguientePosicion++,
        });
        anadidos++;
      }
      return { listId: lista.id, added: anadidos, updated: actualizados, skipped: sinEnlace.size };
    });
  }

  return { cocinar, generarCompra };
}

export type ServicioCocina = ReturnType<typeof crearServicioCocina>;
