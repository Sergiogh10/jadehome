import { and, eq, isNull } from "drizzle-orm";
import { z } from "zod";
import type { Ejecutor, Viewer } from "../db/types.js";
import { prohibido } from "../lib/errors.js";
import * as auth from "../repos/auth-repo.js";
import { products, shoppingItems, shoppingLists, stores } from "../db/schema.js";
import type { TablaSync } from "./entidades.js";
import { definirEntidad } from "./entidades.js";

// Entidades de la compra (docs/DATA_MODEL.md §6). Todas son SIEMPRE familiares: el ámbito lo fija el servidor.

const texto = (max: number) => z.string().trim().min(1).max(max);
const textoOpc = (max: number) => z.string().trim().max(max).nullish();
const cantidad = z.number().min(0).max(1_000_000_000).nullish();
const centimos = z.number().int().min(0).max(100_000_000_000).nullish();
const idOpc = z.uuid().nullish();
const nulo = <T>(v: T | null | undefined): T | null => v ?? null;
const vacio = (v: string | null | undefined): string | null => (v && v.length > 0 ? v : null);

/** El registro al que se apunta debe existir, no estar borrado y ser de la MISMA familia que quien escribe. */
export async function exigirEnFamilia(tx: Ejecutor, tabla: TablaSync, viewer: Viewer, id: string | null | undefined): Promise<void> {
  if (!id) return;
  const [fila] = await tx
    .select({ id: tabla.id })
    .from(tabla)
    .where(and(eq(tabla.id, id), eq(tabla.familyId, viewer.familyId), isNull(tabla.deletedAt)))
    .limit(1);
  if (!fila) throw prohibido(); // no se distingue «no existe» de «es de otra familia»
}

export async function exigirMiembro(tx: Ejecutor, viewer: Viewer, userId: string | null | undefined): Promise<void> {
  if (!userId) return;
  const miembros = await auth.miembrosDeFamilia(tx, viewer.familyId);
  if (!miembros.some((m) => m.userId === userId)) throw prohibido();
}

const tienda = z.object({
  name: texto(80),
  color: texto(16),
  categoryOrder: z.array(texto(40)).max(60),
});
export const tiendas = definirEntidad({
  nombre: "stores",
  tabla: stores,
  scopeFijo: "family",
  schema: tienda,
  aColumnas: (d) => ({ name: d.name, color: d.color, categoryOrder: d.categoryOrder }),
  aDatos: (f) => ({ name: String(f["name"]), color: String(f["color"]), categoryOrder: f["categoryOrder"] as string[] }),
  descripcion: (d) => `el supermercado «${d.name}»`,
});

const producto = z.object({
  name: texto(120),
  brand: textoOpc(80),
  barcode: textoOpc(32),
  category: textoOpc(40),
  defaultUnit: textoOpc(16),
  tracking: z.enum(["exact", "simple"]),
  minQuantity: cantidad,
  usualPriceCents: centimos,
  defaultLocationId: idOpc,
  autoRestock: z.boolean(),
});
export const productos = definirEntidad({
  nombre: "products",
  tabla: products,
  scopeFijo: "family",
  actividad: "nunca", // el catálogo cambia mucho y no interesa en el centro de actividad
  schema: producto,
  aColumnas: (d) => ({
    name: d.name, brand: vacio(d.brand), barcode: vacio(d.barcode), category: vacio(d.category), defaultUnit: vacio(d.defaultUnit),
    tracking: d.tracking, minQuantity: nulo(d.minQuantity), usualPriceCents: nulo(d.usualPriceCents),
    defaultLocationId: nulo(d.defaultLocationId), autoRestock: d.autoRestock,
  }),
  aDatos: (f) => ({
    name: String(f["name"]), brand: nulo(f["brand"] as string | null), barcode: nulo(f["barcode"] as string | null),
    category: nulo(f["category"] as string | null), defaultUnit: nulo(f["defaultUnit"] as string | null),
    tracking: f["tracking"] === "exact" ? ("exact" as const) : ("simple" as const),
    minQuantity: nulo(f["minQuantity"] as number | null), usualPriceCents: nulo(f["usualPriceCents"] as number | null),
    defaultLocationId: nulo(f["defaultLocationId"] as string | null), autoRestock: Boolean(f["autoRestock"]),
  }),
  descripcion: (d) => `el producto «${d.name}»`,
});

const lista = z.object({
  name: texto(80),
  storeId: idOpc,
  status: z.enum(["active", "archived"]),
  archivedAt: z.iso.datetime().nullish(),
});
export const listas = definirEntidad({
  nombre: "shopping_lists",
  tabla: shoppingLists,
  scopeFijo: "family",
  schema: lista,
  aColumnas: (d) => ({ name: d.name, storeId: nulo(d.storeId), status: d.status, archivedAt: d.archivedAt ? new Date(d.archivedAt) : null }),
  aDatos: (f) => ({
    name: String(f["name"]), storeId: nulo(f["storeId"] as string | null), status: f["status"] === "archived" ? ("archived" as const) : ("active" as const),
    archivedAt: f["archivedAt"] ? (f["archivedAt"] as Date).toISOString() : null,
  }),
  descripcion: (d) => `la lista «${d.name}»`,
  validarRelaciones: (tx, v, d) => exigirEnFamilia(tx, stores, v, d.storeId),
});

const articulo = z.object({
  listId: z.uuid(),
  productId: idOpc,
  name: texto(120),
  quantity: cantidad,
  unit: textoOpc(16),
  category: textoOpc(40),
  notes: textoOpc(255),
  priceCents: centimos,
  checkedBy: idOpc,
  checkedAt: z.iso.datetime().nullish(),
  position: z.number().int().min(0).max(1_000_000),
});
export const articulos = definirEntidad({
  nombre: "shopping_items",
  tabla: shoppingItems,
  scopeFijo: "family",
  actividad: "solo-alta", // marcar y desmarcar a diario no debe llenar el centro de actividad
  schema: articulo,
  aColumnas: (d) => ({
    listId: d.listId, productId: nulo(d.productId), name: d.name, quantity: nulo(d.quantity), unit: vacio(d.unit), category: vacio(d.category),
    notes: vacio(d.notes), priceCents: nulo(d.priceCents), checkedBy: nulo(d.checkedBy), checkedAt: d.checkedAt ? new Date(d.checkedAt) : null,
    position: d.position,
  }),
  aDatos: (f) => ({
    listId: String(f["listId"]), productId: nulo(f["productId"] as string | null), name: String(f["name"]),
    quantity: nulo(f["quantity"] as number | null), unit: nulo(f["unit"] as string | null), category: nulo(f["category"] as string | null),
    notes: nulo(f["notes"] as string | null), priceCents: nulo(f["priceCents"] as number | null), checkedBy: nulo(f["checkedBy"] as string | null),
    checkedAt: f["checkedAt"] ? (f["checkedAt"] as Date).toISOString() : null, position: Number(f["position"]),
  }),
  descripcion: (d) => `«${d.name}» en la lista`,
  async validarRelaciones(tx, v, d) {
    await exigirEnFamilia(tx, shoppingLists, v, d.listId);
    await exigirEnFamilia(tx, products, v, d.productId);
    await exigirMiembro(tx, v, d.checkedBy);
  },
});
