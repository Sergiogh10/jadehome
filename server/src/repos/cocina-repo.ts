import { and, asc, between, eq, inArray, isNull } from "drizzle-orm";
import type { Ejecutor } from "../db/types.js";
import { mealPlanEntries, pantryItems, pantryMovements, products, recipeIngredients, recipes, shoppingItems, shoppingLists } from "../db/schema.js";

// Consultas de los comandos de cocina. Todas filtran por familia (los datos de cocina son siempre familiares).

export type EntradaMenuFila = typeof mealPlanEntries.$inferSelect;
export type RecetaFila = typeof recipes.$inferSelect;
export type IngredienteFila = typeof recipeIngredients.$inferSelect;
export type ArticuloDespensaFila = typeof pantryItems.$inferSelect;
export type ArticuloListaFila = typeof shoppingItems.$inferSelect;

export async function entradaDeFamilia(ex: Ejecutor, familyId: string, id: string): Promise<EntradaMenuFila | undefined> {
  const [f] = await ex.select().from(mealPlanEntries).where(and(eq(mealPlanEntries.id, id), eq(mealPlanEntries.familyId, familyId), isNull(mealPlanEntries.deletedAt))).limit(1);
  return f;
}

export async function recetaDeFamilia(ex: Ejecutor, familyId: string, id: string): Promise<RecetaFila | undefined> {
  const [f] = await ex.select().from(recipes).where(and(eq(recipes.id, id), eq(recipes.familyId, familyId), isNull(recipes.deletedAt))).limit(1);
  return f;
}

export async function articuloDespensaDeFamilia(ex: Ejecutor, familyId: string, id: string): Promise<ArticuloDespensaFila | undefined> {
  const [f] = await ex.select().from(pantryItems).where(and(eq(pantryItems.id, id), eq(pantryItems.familyId, familyId), isNull(pantryItems.deletedAt))).limit(1);
  return f;
}

export async function actualizarArticuloDespensa(ex: Ejecutor, id: string, cambios: Partial<typeof pantryItems.$inferInsert>): Promise<void> {
  await ex.update(pantryItems).set(cambios).where(eq(pantryItems.id, id));
}

export async function insertarMovimiento(ex: Ejecutor, fila: typeof pantryMovements.$inferInsert): Promise<void> {
  await ex.insert(pantryMovements).values(fila);
}

export async function actualizarEntrada(ex: Ejecutor, id: string, cambios: Partial<typeof mealPlanEntries.$inferInsert>): Promise<void> {
  await ex.update(mealPlanEntries).set(cambios).where(eq(mealPlanEntries.id, id));
}

/** Comidas con receta, sin cocinar, entre dos días (incluidos). */
export async function entradasPorCocinar(ex: Ejecutor, familyId: string, desde: string, hasta: string): Promise<EntradaMenuFila[]> {
  return ex
    .select()
    .from(mealPlanEntries)
    .where(and(eq(mealPlanEntries.familyId, familyId), isNull(mealPlanEntries.deletedAt), isNull(mealPlanEntries.cookedAt), between(mealPlanEntries.date, desde, hasta)))
    .orderBy(asc(mealPlanEntries.date));
}

export async function recetasPorId(ex: Ejecutor, familyId: string, ids: string[]): Promise<RecetaFila[]> {
  if (ids.length === 0) return [];
  return ex.select().from(recipes).where(and(eq(recipes.familyId, familyId), isNull(recipes.deletedAt), inArray(recipes.id, ids)));
}

export async function ingredientesDe(ex: Ejecutor, familyId: string, recipeIds: string[]): Promise<IngredienteFila[]> {
  if (recipeIds.length === 0) return [];
  return ex.select().from(recipeIngredients).where(and(eq(recipeIngredients.familyId, familyId), isNull(recipeIngredients.deletedAt), inArray(recipeIngredients.recipeId, recipeIds)));
}

export async function despensaDeProductos(ex: Ejecutor, familyId: string, productIds: string[]): Promise<ArticuloDespensaFila[]> {
  if (productIds.length === 0) return [];
  return ex.select().from(pantryItems).where(and(eq(pantryItems.familyId, familyId), isNull(pantryItems.deletedAt), inArray(pantryItems.productId, productIds)));
}

export async function productosPorId(ex: Ejecutor, familyId: string, ids: string[]): Promise<Array<typeof products.$inferSelect>> {
  if (ids.length === 0) return [];
  return ex.select().from(products).where(and(eq(products.familyId, familyId), isNull(products.deletedAt), inArray(products.id, ids)));
}

/** La lista pedida o, si no se da, la activa más antigua. */
export async function listaParaCompra(ex: Ejecutor, familyId: string, listId: string | null | undefined): Promise<{ id: string } | undefined> {
  const base = and(eq(shoppingLists.familyId, familyId), isNull(shoppingLists.deletedAt));
  const [l] = listId
    ? await ex.select({ id: shoppingLists.id }).from(shoppingLists).where(and(base, eq(shoppingLists.id, listId))).limit(1)
    : await ex.select({ id: shoppingLists.id }).from(shoppingLists).where(and(base, eq(shoppingLists.status, "active"))).orderBy(asc(shoppingLists.createdAt)).limit(1);
  return l;
}

export async function articulosAbiertos(ex: Ejecutor, familyId: string, listId: string, productIds: string[]): Promise<ArticuloListaFila[]> {
  if (productIds.length === 0) return [];
  return ex
    .select()
    .from(shoppingItems)
    .where(and(eq(shoppingItems.familyId, familyId), eq(shoppingItems.listId, listId), isNull(shoppingItems.deletedAt), isNull(shoppingItems.checkedAt), inArray(shoppingItems.productId, productIds)));
}

export async function actualizarArticuloLista(ex: Ejecutor, id: string, cambios: Partial<typeof shoppingItems.$inferInsert>): Promise<void> {
  await ex.update(shoppingItems).set(cambios).where(eq(shoppingItems.id, id));
}

export async function insertarArticuloLista(ex: Ejecutor, fila: typeof shoppingItems.$inferInsert): Promise<void> {
  await ex.insert(shoppingItems).values(fila);
}
