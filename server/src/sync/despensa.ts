import { and, asc, eq, isNull, max } from "drizzle-orm";
import { z } from "zod";
import type { Ejecutor, Viewer } from "../db/types.js";
import { pantryItems, pantryLocations, pantryMovements, products, purchases, shoppingItems, shoppingLists } from "../db/schema.js";
import { uuidv7 } from "../lib/uuid.js";
import * as repo from "../repos/sync-repo.js";
import { exigirEnFamilia } from "./compra.js";
import { definirEntidad } from "./entidades.js";

// Entidades de la despensa (docs/DATA_MODEL.md §6). Siempre familiares.

const texto = (max: number) => z.string().trim().min(1).max(max);
const cantidad = z.number().min(0).max(1_000_000_000).nullish();
const fechaDia = z.iso.date().nullish();
const nulo = <T>(v: T | null | undefined): T | null => v ?? null;

export const ubicaciones = definirEntidad({
  nombre: "pantry_locations",
  tabla: pantryLocations,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({ name: texto(60), icon: texto(40), position: z.number().int().min(0).max(10_000) }),
  aColumnas: (d) => ({ name: d.name, icon: d.icon, position: d.position }),
  aDatos: (f) => ({ name: String(f["name"]), icon: String(f["icon"]), position: Number(f["position"]) }),
  descripcion: (d) => `la ubicación «${d.name}»`,
});

const articuloDespensa = z.object({
  productId: z.uuid(),
  locationId: z.uuid(),
  quantity: cantidad,
  level: z.enum(["available", "low", "out"]).nullish(),
  unit: z.string().trim().max(16).nullish(),
  purchasedOn: fechaDia,
  expiresOn: fechaDia,
});

export const articulosDespensa = definirEntidad({
  nombre: "pantry_items",
  tabla: pantryItems,
  scopeFijo: "family",
  actividad: "nunca", // consumir y reponer a diario no debe llenar el centro de actividad
  schema: articuloDespensa,
  aColumnas: (d) => ({
    productId: d.productId, locationId: d.locationId, quantity: nulo(d.quantity), level: nulo(d.level),
    unit: d.unit && d.unit.length > 0 ? d.unit : null, purchasedOn: nulo(d.purchasedOn), expiresOn: nulo(d.expiresOn),
  }),
  aDatos: (f) => ({
    productId: String(f["productId"]), locationId: String(f["locationId"]), quantity: nulo(f["quantity"] as number | null),
    level: nulo(f["level"] as "available" | "low" | "out" | null), unit: nulo(f["unit"] as string | null),
    purchasedOn: nulo(f["purchasedOn"] as string | null), expiresOn: nulo(f["expiresOn"] as string | null),
  }),
  descripcion: () => "un producto de la despensa",
  async validarRelaciones(tx, v, d) {
    await exigirEnFamilia(tx, products, v, d.productId);
    await exigirEnFamilia(tx, pantryLocations, v, d.locationId);
  },
  despuesDeGuardar: (tx, v, _id, d) => reponerSiHaceFalta(tx, v, d.productId, d.quantity ?? null, d.level ?? null),
});

export const movimientos = definirEntidad({
  nombre: "pantry_movements",
  tabla: pantryMovements,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({
    pantryItemId: z.uuid(),
    delta: z.number().min(-1_000_000_000).max(1_000_000_000),
    reason: z.enum(["purchase", "consumed", "cooked", "expired", "correction"]),
    refEntity: z.string().trim().max(40).nullish(),
    refId: z.uuid().nullish(),
  }),
  aColumnas: (d) => ({ pantryItemId: d.pantryItemId, delta: d.delta, reason: d.reason, refEntity: nulo(d.refEntity), refId: nulo(d.refId) }),
  aDatos: (f) => ({
    pantryItemId: String(f["pantryItemId"]), delta: Number(f["delta"]), reason: f["reason"] as "purchase" | "consumed" | "cooked" | "expired" | "correction",
    refEntity: nulo(f["refEntity"] as string | null), refId: nulo(f["refId"] as string | null),
  }),
  descripcion: () => "un movimiento de la despensa",
  validarRelaciones: (tx, v, d) => exigirEnFamilia(tx, pantryItems, v, d.pantryItemId),
});

/** Solo lectura: las compras las crea `confirm_purchase`. Si pagó una persona con su dinero, solo ella las ve. */
export const compras = definirEntidad({
  nombre: "purchases",
  tabla: purchases,
  scopeFijo: null,
  actividad: "nunca",
  soloServidor: true,
  schema: z.object({
    listId: z.uuid().nullish(), storeId: z.uuid().nullish(), date: z.iso.date(), totalCents: z.number().int().min(0),
    itemCount: z.number().int().min(0), scope: z.enum(["personal", "family"]),
  }),
  aColumnas: (d) => ({ listId: nulo(d.listId), storeId: nulo(d.storeId), date: d.date, totalCents: d.totalCents, itemCount: d.itemCount }),
  aDatos: (f) => ({
    listId: nulo(f["listId"] as string | null), storeId: nulo(f["storeId"] as string | null), date: String(f["date"]),
    totalCents: Number(f["totalCents"]), itemCount: Number(f["itemCount"]), scope: f["scope"] === "personal" ? ("personal" as const) : ("family" as const),
  }),
  descripcion: () => "una compra",
});

/**
 * Regla de reposición (docs/DATA_MODEL.md §6): si un producto llega a «agotado» o baja de su mínimo y tiene
 * `auto_restock`, se añade a la lista activa más antigua, sin duplicar si ya está pendiente.
 */
export async function reponerSiHaceFalta(tx: Ejecutor, viewer: Viewer, productId: string, cantidadActual: number | null, nivel: string | null): Promise<void> {
  const [p] = await tx.select().from(products).where(and(eq(products.id, productId), eq(products.familyId, viewer.familyId), isNull(products.deletedAt))).limit(1);
  if (!p || !p.autoRestock) return;
  const agotado = nivel === "out" || (cantidadActual !== null && cantidadActual <= 0);
  const bajoMinimo = cantidadActual !== null && p.minQuantity !== null && cantidadActual < p.minQuantity;
  if (!agotado && !bajoMinimo && nivel !== "low") return;

  const [lista] = await tx
    .select({ id: shoppingLists.id })
    .from(shoppingLists)
    .where(and(eq(shoppingLists.familyId, viewer.familyId), eq(shoppingLists.status, "active"), isNull(shoppingLists.deletedAt)))
    .orderBy(asc(shoppingLists.createdAt))
    .limit(1);
  if (!lista) return;
  const [duplicado] = await tx
    .select({ id: shoppingItems.id })
    .from(shoppingItems)
    .where(and(eq(shoppingItems.familyId, viewer.familyId), eq(shoppingItems.listId, lista.id), eq(shoppingItems.productId, productId), isNull(shoppingItems.deletedAt), isNull(shoppingItems.checkedAt)))
    .limit(1);
  if (duplicado) return;

  const [pos] = await tx.select({ m: max(shoppingItems.position) }).from(shoppingItems).where(eq(shoppingItems.listId, lista.id));
  const ahora = new Date();
  await tx.insert(shoppingItems).values({
    id: uuidv7(), familyId: viewer.familyId, ownerId: viewer.userId, scope: "family", version: 1, serverSeq: await repo.siguienteSeq(tx),
    createdAt: ahora, updatedAt: ahora, listId: lista.id, productId, name: p.name, quantity: p.minQuantity ?? 1, unit: p.defaultUnit,
    category: p.category, notes: null, priceCents: p.usualPriceCents, checkedBy: null, checkedAt: null, position: (pos?.m ?? -1) + 1,
  });
}

