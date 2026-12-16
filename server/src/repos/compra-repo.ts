import { and, eq, isNotNull, isNull } from "drizzle-orm";
import type { Ejecutor } from "../db/types.js";
import { pantryItems, pantryLocations, pantryMovements, products, purchases, shoppingItems, shoppingLists, stores } from "../db/schema.js";

// Repositorio de `confirm_purchase`. Todo se filtra por la familia del Viewer (docs/PRIVACY.md §3).

export type ProductoFila = typeof products.$inferSelect;
export type ArticuloFila = typeof shoppingItems.$inferSelect;
export type ArticuloDespensaFila = typeof pantryItems.$inferSelect;

export async function compraPorId(ex: Ejecutor, familyId: string, id: string) {
  const [c] = await ex.select().from(purchases).where(and(eq(purchases.id, id), eq(purchases.familyId, familyId))).limit(1);
  return c;
}

export async function listaDeFamilia(ex: Ejecutor, familyId: string, id: string) {
  const [l] = await ex.select().from(shoppingLists).where(and(eq(shoppingLists.id, id), eq(shoppingLists.familyId, familyId), isNull(shoppingLists.deletedAt))).limit(1);
  return l;
}

export async function tiendaDeFamilia(ex: Ejecutor, familyId: string, id: string) {
  const [s] = await ex.select({ id: stores.id }).from(stores).where(and(eq(stores.id, id), eq(stores.familyId, familyId), isNull(stores.deletedAt))).limit(1);
  return s;
}

export async function ubicacionDeFamilia(ex: Ejecutor, familyId: string, id: string) {
  const [u] = await ex.select().from(pantryLocations).where(and(eq(pantryLocations.id, id), eq(pantryLocations.familyId, familyId), isNull(pantryLocations.deletedAt))).limit(1);
  return u;
}

export async function primeraUbicacion(ex: Ejecutor, familyId: string) {
  const [u] = await ex.select().from(pantryLocations).where(and(eq(pantryLocations.familyId, familyId), isNull(pantryLocations.deletedAt))).orderBy(pantryLocations.position).limit(1);
  return u;
}

export async function insertarUbicacion(ex: Ejecutor, fila: typeof pantryLocations.$inferInsert): Promise<void> {
  await ex.insert(pantryLocations).values(fila);
}

/** Artículos de la lista que están marcados como comprados y siguen vivos. Se bloquean hasta el final de la transacción. */
export async function articulosComprados(ex: Ejecutor, familyId: string, listId: string): Promise<ArticuloFila[]> {
  return ex
    .select()
    .from(shoppingItems)
    .where(and(eq(shoppingItems.familyId, familyId), eq(shoppingItems.listId, listId), isNull(shoppingItems.deletedAt), isNotNull(shoppingItems.checkedAt)))
    .for("update");
}

export async function productoDeFamilia(ex: Ejecutor, familyId: string, id: string): Promise<ProductoFila | undefined> {
  const [p] = await ex.select().from(products).where(and(eq(products.id, id), eq(products.familyId, familyId), isNull(products.deletedAt))).limit(1);
  return p;
}

export async function insertarProducto(ex: Ejecutor, fila: typeof products.$inferInsert): Promise<void> {
  await ex.insert(products).values(fila);
}

export async function articuloDespensaDe(ex: Ejecutor, familyId: string, productId: string, locationId: string): Promise<ArticuloDespensaFila | undefined> {
  const [a] = await ex
    .select()
    .from(pantryItems)
    .where(and(eq(pantryItems.familyId, familyId), eq(pantryItems.productId, productId), eq(pantryItems.locationId, locationId), isNull(pantryItems.deletedAt)))
    .limit(1)
    .for("update");
  return a;
}

export async function insertarArticuloDespensa(ex: Ejecutor, fila: typeof pantryItems.$inferInsert): Promise<void> {
  await ex.insert(pantryItems).values(fila);
}

export async function actualizarArticuloDespensa(ex: Ejecutor, id: string, cambios: Partial<typeof pantryItems.$inferInsert>): Promise<void> {
  await ex.update(pantryItems).set(cambios).where(eq(pantryItems.id, id));
}

export async function insertarMovimiento(ex: Ejecutor, fila: typeof pantryMovements.$inferInsert): Promise<void> {
  await ex.insert(pantryMovements).values(fila);
}

export async function retirarArticuloDeLista(ex: Ejecutor, id: string, cambios: Partial<typeof shoppingItems.$inferInsert>): Promise<void> {
  await ex.update(shoppingItems).set(cambios).where(eq(shoppingItems.id, id));
}

export async function insertarCompra(ex: Ejecutor, fila: typeof purchases.$inferInsert): Promise<void> {
  await ex.insert(purchases).values(fila);
}
