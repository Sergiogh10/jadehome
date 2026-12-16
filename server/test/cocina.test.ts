import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

interface Cambio { entity: string; id: string; op: "upsert" | "delete"; baseVersion: number; data?: Record<string, unknown> }
interface Registro { entity: string; id: string; deletedAt: string | null; data: Record<string, unknown> }
interface Pull { changes: Registro[]; activity: Array<{ summary: string }> }

const push = (u: Usuario, changes: Cambio[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
async function pull(u: Usuario): Promise<Pull> {
  return (await e.app.inject({ method: "GET", url: "/sync/pull?since=0&limit=500", headers: u.auth })).json() as Pull;
}
const alta = (entity: string, id: string, data: Record<string, unknown>): Cambio => ({ entity, id, op: "upsert", baseVersion: 0, data });
const receta = (extra: Record<string, unknown> = {}) => ({
  name: "Curry de pollo suave", servings: 2, prepMinutes: 15, cookMinutes: 25, difficulty: "easy", categories: ["Entre semana"], source: null, rating: 5, isFavorite: false, ...extra,
});
const ingrediente = (recipeId: string, extra: Record<string, unknown> = {}) => ({
  recipeId, productId: null, name: "Cebolla", quantity: 1, unit: "ud", optional: false, position: 0, ...extra,
});

describe("recetario", () => {
  it("receta, ingredientes y pasos los ven y editan los dos", async () => {
    const { sergio, helena } = await e.crearPareja();
    const r = uuidv7();
    const res = await push(sergio, [
      alta("recipes", r, receta()),
      alta("recipe_ingredients", uuidv7(), ingrediente(r)),
      alta("recipe_steps", uuidv7(), { recipeId: r, position: 0, text: "Pica la cebolla.", timerSeconds: 300 }),
    ]);
    expect(res.statusCode).toBe(200);
    const p = await pull(helena);
    expect(p.changes.map((c) => c.entity).sort()).toEqual(["recipe_ingredients", "recipe_steps", "recipes"]);
    // Helena marca la receta como favorita.
    expect((await push(helena, [{ entity: "recipes", id: r, op: "upsert", baseVersion: 1, data: receta({ isFavorite: true }) }])).statusCode).toBe(200);
  });

  it("guardar una receta deja «ha guardado la receta» en la actividad; sus ingredientes no", async () => {
    const { sergio, helena } = await e.crearPareja();
    const r = uuidv7();
    await push(sergio, [alta("recipes", r, receta()), alta("recipe_ingredients", uuidv7(), ingrediente(r))]);
    const a = (await pull(helena)).activity;
    expect(a.map((x) => x.summary)).toEqual(["Sergio ha guardado la receta «Curry de pollo suave»"]);
  });

  it("valida: comensales, valoración, dificultad, categorías, tiempos y paso vacío", async () => {
    const { sergio } = await e.crearPareja();
    const r = uuidv7();
    for (const extra of [{ servings: 0 }, { servings: 101 }, { rating: 6 }, { difficulty: "imposible" }, { prepMinutes: -1 }, { categories: Array(13).fill("x") }, { name: "  " }]) {
      expect((await push(sergio, [alta("recipes", uuidv7(), receta(extra))])).statusCode).toBe(400);
    }
    await push(sergio, [alta("recipes", r, receta())]);
    expect((await push(sergio, [alta("recipe_steps", uuidv7(), { recipeId: r, position: 0, text: " ", timerSeconds: null })])).statusCode).toBe(400);
    expect((await push(sergio, [alta("recipe_steps", uuidv7(), { recipeId: r, position: 0, text: "x", timerSeconds: 0 })])).statusCode).toBe(400);
    expect((await push(sergio, [alta("recipe_ingredients", uuidv7(), ingrediente(r, { quantity: -2 }))])).statusCode).toBe(400);
  });

  it("no se puede colgar ingredientes, pasos ni producto de otra familia", async () => {
    const { sergio } = await e.crearPareja();
    const ajena = await e.crearOtraFamilia();
    const suya = uuidv7(), prod = uuidv7();
    await push(ajena, [
      alta("recipes", suya, receta()),
      alta("products", prod, { name: "Suyo", brand: null, barcode: null, category: null, defaultUnit: null, tracking: "simple", minQuantity: null, usualPriceCents: null, defaultLocationId: null, autoRestock: false }),
    ]);
    expect((await push(sergio, [alta("recipe_ingredients", uuidv7(), ingrediente(suya))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("recipe_steps", uuidv7(), { recipeId: suya, position: 0, text: "x", timerSeconds: null })])).statusCode).toBe(403);
    const mia = uuidv7();
    await push(sergio, [alta("recipes", mia, receta())]);
    expect((await push(ajena, [alta("recipe_ingredients", uuidv7(), ingrediente(suya, { productId: prod }))])).statusCode).toBe(200); // el producto existe y es de su familia
    expect((await push(sergio, [alta("recipe_ingredients", uuidv7(), ingrediente(mia, { productId: prod }))])).statusCode).toBe(403);
  });

  it("otra familia no ve nada del recetario ni del menú", async () => {
    const { sergio } = await e.crearPareja();
    const r = uuidv7(), slot = uuidv7();
    await push(sergio, [alta("recipes", r, receta()), alta("meal_slots", slot, { name: "Comida", position: 1, enabled: true })]);
    const intrusa = await e.crearOtraFamilia();
    const p = await pull(intrusa);
    expect(p.changes).toHaveLength(0);
    expect(p.activity).toHaveLength(0);
  });
});

describe("menú semanal", () => {
  const entrada = (slotId: string, extra: Record<string, unknown> = {}) => ({ date: "2026-12-21", slotId, recipeId: null, freeText: "Sobras", servings: 2, cookedAt: null, ...extra });

  it("una comida lleva receta o texto libre, y el momento y la receta deben ser de la familia", async () => {
    const { sergio, helena } = await e.crearPareja();
    const slot = uuidv7(), r = uuidv7();
    await push(sergio, [alta("meal_slots", slot, { name: "Comida", position: 1, enabled: true }), alta("recipes", r, receta())]);
    expect((await push(helena, [alta("meal_plan_entries", uuidv7(), entrada(slot, { recipeId: r, freeText: null }))])).statusCode).toBe(200);
    expect((await push(helena, [alta("meal_plan_entries", uuidv7(), entrada(slot))])).statusCode).toBe(200);
    expect((await push(helena, [alta("meal_plan_entries", uuidv7(), entrada(slot, { freeText: null }))])).statusCode).toBe(400);
    expect((await push(helena, [alta("meal_plan_entries", uuidv7(), entrada(slot, { date: "21/12/2026" }))])).statusCode).toBe(400);
    expect((await push(helena, [alta("meal_plan_entries", uuidv7(), entrada(slot, { servings: 0 }))])).statusCode).toBe(400);
    const ajena = await e.crearOtraFamilia();
    const slotAjeno = uuidv7();
    await push(ajena, [alta("meal_slots", slotAjeno, { name: "Cena", position: 2, enabled: true })]);
    expect((await push(helena, [alta("meal_plan_entries", uuidv7(), entrada(slotAjeno))])).statusCode).toBe(403);
  });
});
