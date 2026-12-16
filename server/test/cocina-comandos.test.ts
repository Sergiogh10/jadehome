import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

interface Cambio { entity: string; id: string; op: "upsert" | "delete"; baseVersion: number; data?: Record<string, unknown> }
interface Registro { entity: string; id: string; version: number; deletedAt: string | null; data: Record<string, unknown> }
interface Pull { changes: Registro[]; activity: Array<{ summary: string }> }

const push = (u: Usuario, changes: Cambio[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
async function pull(u: Usuario): Promise<Pull> { return (await e.app.inject({ method: "GET", url: "/sync/pull?since=0&limit=500", headers: u.auth })).json() as Pull; }
const de = (p: Pull, entity: string) => p.changes.filter((c) => c.entity === entity && !c.deletedAt);
const alta = (entity: string, id: string, data: Record<string, unknown>): Cambio => ({ entity, id, op: "upsert", baseVersion: 0, data });
const comando = (u: Usuario, nombre: string, body: Record<string, unknown>) => e.app.inject({ method: "POST", url: `/commands/${nombre}`, headers: u.auth, payload: body });

const producto = (name: string, extra: Record<string, unknown> = {}) => ({
  name, brand: null, barcode: null, category: "Despensa", defaultUnit: "g", tracking: "exact", minQuantity: null, usualPriceCents: 150, defaultLocationId: null, autoRestock: false, ...extra,
});
const existencia = (productId: string, locationId: string, extra: Record<string, unknown> = {}) => ({ productId, locationId, quantity: 300, level: null, unit: "g", purchasedOn: null, expiresOn: null, ...extra });
const receta = { name: "Curry de pollo", servings: 2, prepMinutes: 15, cookMinutes: 25, difficulty: "easy", categories: null, source: null, rating: null, isFavorite: false };
const ingrediente = (recipeId: string, productId: string | null, name: string, quantity: number | null, unit: string | null, extra: Record<string, unknown> = {}) => ({
  recipeId, productId, name, quantity, unit, optional: false, position: 0, ...extra,
});
const comida = (slotId: string, recipeId: string | null, extra: Record<string, unknown> = {}) => ({ date: "2026-12-21", slotId, recipeId, freeText: recipeId ? null : "Sobras", servings: 2, cookedAt: null, ...extra });

async function escenario() {
  const { sergio, helena } = await e.crearPareja();
  const ids = { pollo: uuidv7(), cebolla: uuidv7(), arroz: uuidv7(), loc: uuidv7(), receta: uuidv7(), slot: uuidv7(), lista: uuidv7(),
    entrada: uuidv7(), itemPollo: uuidv7(), itemArroz: uuidv7() };
  const res = await push(sergio, [
    alta("products", ids.pollo, producto("Pollo")), alta("products", ids.cebolla, producto("Cebolla", { defaultUnit: "ud" })), alta("products", ids.arroz, producto("Arroz", { tracking: "simple" })),
    alta("pantry_locations", ids.loc, { name: "Despensa", icon: "cabinet", position: 0 }),
    alta("pantry_items", ids.itemPollo, existencia(ids.pollo, ids.loc)),
    alta("pantry_items", ids.itemArroz, existencia(ids.arroz, ids.loc, { quantity: null, level: "available", unit: null })),
    alta("shopping_lists", ids.lista, { name: "Semana", storeId: null, status: "active", archivedAt: null }),
    alta("recipes", ids.receta, receta),
    alta("recipe_ingredients", uuidv7(), ingrediente(ids.receta, ids.pollo, "Pollo", 400, "g")),
    alta("recipe_ingredients", uuidv7(), ingrediente(ids.receta, ids.cebolla, "Cebolla", 1, "ud", { position: 1 })),
    alta("recipe_ingredients", uuidv7(), ingrediente(ids.receta, ids.arroz, "Arroz", 150, "g", { position: 2 })),
    alta("recipe_ingredients", uuidv7(), ingrediente(ids.receta, null, "Cilantro", 1, "puñado", { position: 3 })),
    alta("recipe_ingredients", uuidv7(), ingrediente(ids.receta, ids.cebolla, "Cebollino", 1, "ud", { position: 4, optional: true })),
    alta("meal_slots", ids.slot, { name: "Comida", position: 1, enabled: true }),
    alta("meal_plan_entries", ids.entrada, comida(ids.slot, ids.receta)),
  ]);
  expect(res.statusCode).toBe(200);
  return { sergio, helena, ...ids };
}

describe("generate_shopping_from_plan", () => {
  const rango = { from: "2026-12-21", to: "2026-12-27" };

  it("añade solo lo que falta: resta despensa (misma unidad o nivel), salta opcionales y sin enlace", async () => {
    const s = await escenario();
    const r = await comando(s.helena, "generate_shopping_from_plan", rango);
    expect(r.statusCode).toBe(200);
    expect(r.json()).toMatchObject({ listId: s.lista, added: 2, updated: 0, skipped: 1 });
    const items = de(await pull(s.sergio), "shopping_items").map((i) => ({ n: i.data["name"], q: i.data["quantity"], p: i.data["productId"] }));
    // Pollo: necesita 400 g, hay 300 → 100. Cebolla: no hay → 1. Arroz: hay (nivel). Cilantro sin enlace → saltado.
    expect(items.sort((a, b) => String(a.n).localeCompare(String(b.n)))).toEqual([{ n: "Cebolla", q: 1, p: s.cebolla }, { n: "Pollo", q: 100, p: s.pollo }]);
  });

  it("escala por los comensales de cada comida y suma las comidas del rango", async () => {
    const s = await escenario();
    await push(s.sergio, [alta("meal_plan_entries", uuidv7(), comida(s.slot, s.receta, { date: "2026-12-22", servings: 4 }))]);
    await comando(s.sergio, "generate_shopping_from_plan", rango);
    const q = Object.fromEntries(de(await pull(s.sergio), "shopping_items").map((i) => [i.data["name"], i.data["quantity"]]));
    expect(q).toEqual({ Pollo: 1200 - 300, Cebolla: 3 }); // (400 + 800) − 300 en casa;  1 + 2
  });

  it("es idempotente: repetirlo no duplica ni suma", async () => {
    const s = await escenario();
    await comando(s.sergio, "generate_shopping_from_plan", rango);
    const otra = await comando(s.helena, "generate_shopping_from_plan", rango);
    expect(otra.json()).toMatchObject({ added: 0, updated: 0 });
    expect(de(await pull(s.sergio), "shopping_items")).toHaveLength(2);
  });

  it("si ya había un artículo abierto lo sube a lo que falta, nunca lo baja", async () => {
    const s = await escenario();
    const abierto = uuidv7();
    await push(s.sergio, [alta("shopping_items", abierto, { listId: s.lista, productId: s.cebolla, name: "Cebolla", quantity: 5, unit: "ud", category: null, notes: null, priceCents: null, checkedBy: null, checkedAt: null, position: 0 })]);
    const r = await comando(s.sergio, "generate_shopping_from_plan", rango);
    expect(r.json()).toMatchObject({ added: 1, updated: 0 }); // la cebolla ya cubría lo que faltaba
    const cebolla = de(await pull(s.sergio), "shopping_items").find((i) => i.id === abierto);
    expect(cebolla?.data["quantity"]).toBe(5);
  });

  it("ignora las comidas ya cocinadas y las de fuera del rango", async () => {
    const s = await escenario();
    await push(s.sergio, [{ entity: "meal_plan_entries", id: s.entrada, op: "upsert", baseVersion: 1, data: comida(s.slot, s.receta, { cookedAt: new Date().toISOString() }) }]);
    await push(s.sergio, [alta("meal_plan_entries", uuidv7(), comida(s.slot, s.receta, { date: "2027-02-01" }))]);
    const r = await comando(s.sergio, "generate_shopping_from_plan", rango);
    expect(r.json()).toMatchObject({ added: 0, updated: 0, skipped: 0 });
  });

  it("valida el rango, exige una lista activa y no acepta listas de otra familia", async () => {
    const s = await escenario();
    expect((await comando(s.sergio, "generate_shopping_from_plan", { from: "2026-12-27", to: "2026-12-21" })).statusCode).toBe(400);
    expect((await comando(s.sergio, "generate_shopping_from_plan", { from: "2026-01-01", to: "2026-12-31" })).statusCode).toBe(400);
    expect((await comando(s.sergio, "generate_shopping_from_plan", { from: "no", to: "no" })).statusCode).toBe(400);
    const ajena = await e.crearOtraFamilia();
    expect((await comando(ajena, "generate_shopping_from_plan", rango)).statusCode).toBe(400); // sin lista activa: no se inventa una
    expect((await comando(ajena, "generate_shopping_from_plan", { ...rango, listId: s.lista })).statusCode).toBe(403);
    expect((await e.app.inject({ method: "POST", url: "/commands/generate_shopping_from_plan", headers: { "x-jh-client": s.sergio.auth["x-jh-client"] }, payload: rango })).statusCode).toBe(401);
  });

  it("no mete en la lista de otra familia aunque se conozcan los ids", async () => {
    const s = await escenario();
    const ajena = await e.crearOtraFamilia();
    const r = await comando(ajena, "generate_shopping_from_plan", rango);
    expect(r.statusCode).toBe(400);
    expect(de(await pull(ajena), "shopping_items")).toHaveLength(0);
    expect(s.lista).toBeDefined();
  });
});

describe("cook_meal", () => {
  it("descuenta lo confirmado, marca la comida y deja movimientos «cooked» y actividad", async () => {
    const s = await escenario();
    const r = await comando(s.helena, "cook_meal", { entryId: s.entrada, consumption: [{ pantryItemId: s.itemPollo, amount: 250 }, { pantryItemId: s.itemArroz, level: "low" }] });
    expect(r.statusCode).toBe(200);
    expect(r.json()).toEqual({ entryId: s.entrada, alreadyCooked: false, movements: 2 });
    const p = await pull(s.sergio);
    expect(de(p, "pantry_items").find((i) => i.id === s.itemPollo)?.data["quantity"]).toBe(50);
    expect(de(p, "pantry_items").find((i) => i.id === s.itemArroz)?.data["level"]).toBe("low");
    expect(de(p, "meal_plan_entries")[0]?.data["cookedAt"]).toBeTruthy();
    const mov = de(p, "pantry_movements").map((m) => ({ d: m.data["delta"], r: m.data["reason"], ref: m.data["refId"] }));
    expect(mov).toContainEqual({ d: -250, r: "cooked", ref: s.entrada });
    expect(p.activity.map((a) => a.summary)).toContain("Helena ha cocinado «Curry de pollo»");
  });

  it("usa las cantidades corregidas, no las de la receta, y nunca deja la despensa en negativo", async () => {
    const s = await escenario();
    await comando(s.sergio, "cook_meal", { entryId: s.entrada, consumption: [{ pantryItemId: s.itemPollo, amount: 9999 }] });
    const p = await pull(s.sergio);
    expect(de(p, "pantry_items").find((i) => i.id === s.itemPollo)?.data["quantity"]).toBe(0);
    expect(de(p, "pantry_movements").map((m) => m.data["delta"])).toEqual([-300]);
  });

  it("es idempotente: cocinar dos veces la misma comida descuenta una sola vez", async () => {
    const s = await escenario();
    const cuerpo = { entryId: s.entrada, consumption: [{ pantryItemId: s.itemPollo, amount: 100 }] };
    await comando(s.sergio, "cook_meal", cuerpo);
    const otra = await comando(s.helena, "cook_meal", cuerpo);
    expect(otra.json()).toMatchObject({ alreadyCooked: true, movements: 0 });
    const p = await pull(s.sergio);
    expect(de(p, "pantry_items").find((i) => i.id === s.itemPollo)?.data["quantity"]).toBe(200);
    expect(de(p, "pantry_movements")).toHaveLength(1);
    expect(p.activity.filter((a) => a.summary.includes("ha cocinado"))).toHaveLength(1);
  });

  it("puede cocinar sin descontar nada y también comidas de texto libre", async () => {
    const s = await escenario();
    const libre = uuidv7();
    await push(s.sergio, [alta("meal_plan_entries", libre, comida(s.slot, null))]);
    const r = await comando(s.sergio, "cook_meal", { entryId: libre, consumption: [] });
    expect(r.json()).toMatchObject({ alreadyCooked: false, movements: 0 });
    expect((await pull(s.helena)).activity.map((a) => a.summary)).toContain("Sergio ha cocinado «Sobras»");
  });

  it("repone si lo cocinado deja agotado un producto con reposición automática", async () => {
    const s = await escenario();
    await push(s.sergio, [{ entity: "products", id: s.pollo, op: "upsert", baseVersion: 1, data: producto("Pollo", { autoRestock: true, minQuantity: 200 }) }]);
    await comando(s.sergio, "cook_meal", { entryId: s.entrada, consumption: [{ pantryItemId: s.itemPollo, amount: 250 }] });
    expect(de(await pull(s.sergio), "shopping_items").map((i) => i.data["name"])).toEqual(["Pollo"]);
  });

  it("todo o nada: un producto ajeno o repetido anula todo el comando", async () => {
    const s = await escenario();
    const ajena = await e.crearOtraFamilia();
    const locAjena = uuidv7(), prodAjeno = uuidv7(), itemAjeno = uuidv7();
    await push(ajena, [alta("products", prodAjeno, producto("Suyo")), alta("pantry_locations", locAjena, { name: "Despensa", icon: "cabinet", position: 0 }), alta("pantry_items", itemAjeno, existencia(prodAjeno, locAjena))]);
    const mezcla = await comando(s.sergio, "cook_meal", { entryId: s.entrada, consumption: [{ pantryItemId: s.itemPollo, amount: 100 }, { pantryItemId: itemAjeno, amount: 1 }] });
    expect(mezcla.statusCode).toBe(403);
    const repetido = await comando(s.sergio, "cook_meal", { entryId: s.entrada, consumption: [{ pantryItemId: s.itemPollo, amount: 1 }, { pantryItemId: s.itemPollo, amount: 1 }] });
    expect(repetido.statusCode).toBe(400);
    const p = await pull(s.sergio);
    expect(de(p, "pantry_items").find((i) => i.id === s.itemPollo)?.data["quantity"]).toBe(300);
    expect(de(p, "meal_plan_entries")[0]?.data["cookedAt"]).toBeNull();
    expect(de(p, "pantry_movements")).toHaveLength(0);
  });

  it("otra familia no puede cocinar ni descontar de la tuya", async () => {
    const s = await escenario();
    const ajena = await e.crearOtraFamilia();
    expect((await comando(ajena, "cook_meal", { entryId: s.entrada, consumption: [] })).statusCode).toBe(403);
    expect((await comando(ajena, "cook_meal", { entryId: uuidv7(), consumption: [{ pantryItemId: s.itemPollo, amount: 1 }] })).statusCode).toBe(403);
    expect((await pull(s.sergio)).changes.find((c) => c.entity === "pantry_items" && c.id === s.itemPollo)?.data["quantity"]).toBe(300);
  });

  it("valida la entrada: sin cantidad ni nivel, negativos o sin sesión", async () => {
    const s = await escenario();
    expect((await comando(s.sergio, "cook_meal", { entryId: s.entrada, consumption: [{ pantryItemId: s.itemPollo }] })).statusCode).toBe(400);
    expect((await comando(s.sergio, "cook_meal", { entryId: s.entrada, consumption: [{ pantryItemId: s.itemPollo, amount: -5 }] })).statusCode).toBe(400);
    expect((await comando(s.sergio, "cook_meal", { entryId: "no-es-uuid", consumption: [] })).statusCode).toBe(400);
    expect((await e.app.inject({ method: "POST", url: "/commands/cook_meal", headers: { "x-jh-client": s.sergio.auth["x-jh-client"] }, payload: { entryId: s.entrada, consumption: [] } })).statusCode).toBe(401);
  });
});
