import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

interface Cambio { entity: string; id: string; op: "upsert" | "delete"; baseVersion: number; data?: Record<string, unknown> }
interface Registro { entity: string; id: string; version: number; deletedAt: string | null; ownerId: string; data: Record<string, unknown> }
interface Pull { changes: Registro[]; activity: Array<{ summary: string }>; next: number }

const push = (u: Usuario, changes: Cambio[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
async function pull(u: Usuario): Promise<Pull> {
  const res = await e.app.inject({ method: "GET", url: "/sync/pull?since=0&limit=500", headers: u.auth });
  expect(res.statusCode).toBe(200);
  return res.json() as Pull;
}
const de = (p: Pull, entity: string) => p.changes.filter((c) => c.entity === entity && !c.deletedAt);
const alta = (entity: string, id: string, data: Record<string, unknown>): Cambio => ({ entity, id, op: "upsert", baseVersion: 0, data });
const confirmar = (u: Usuario, body: Record<string, unknown>) => e.app.inject({ method: "POST", url: "/commands/confirm_purchase", headers: u.auth, payload: body });

const lista = { name: "Semana", storeId: null, status: "active", archivedAt: null };
const articulo = (listId: string, name: string, extra: Record<string, unknown> = {}) => ({
  listId, productId: null, name, quantity: 2, unit: "ud", category: "Despensa", notes: null, priceCents: 150, checkedBy: null, checkedAt: null, position: 0, ...extra,
});
const marcado = (u: Usuario) => ({ checkedBy: u.userId, checkedAt: new Date().toISOString() });
const producto = (name: string, extra: Record<string, unknown> = {}) => ({
  name, brand: null, barcode: null, category: "Despensa", defaultUnit: "ud", tracking: "simple", minQuantity: null, usualPriceCents: 150, defaultLocationId: null, autoRestock: false, ...extra,
});

async function escenario() {
  const { sergio, helena } = await e.crearPareja();
  const lst = uuidv7(), a1 = uuidv7(), a2 = uuidv7(), a3 = uuidv7();
  await push(sergio, [
    alta("shopping_lists", lst, lista),
    alta("shopping_items", a1, articulo(lst, "Arroz", marcado(sergio))),
    alta("shopping_items", a2, articulo(lst, "Leche", { ...marcado(helena), quantity: 3, priceCents: 100 })),
    alta("shopping_items", a3, articulo(lst, "Sin coger")),
  ]);
  return { sergio, helena, lst, a1, a2, a3 };
}
const cuerpo = (lst: string, extra: Record<string, unknown> = {}) => ({ purchaseId: uuidv7(), listId: lst, date: "2026-12-16", paidScope: "family", ...extra });

describe("confirm_purchase", () => {
  it("pasa lo comprado a la despensa, retira esos artículos y guarda el total", async () => {
    const { sergio, helena, lst, a3 } = await escenario();
    const res = await confirmar(sergio, cuerpo(lst));
    expect(res.statusCode).toBe(200);
    // 150 × 2 + 100 × 3
    expect(res.json()).toMatchObject({ totalCents: 600, itemCount: 2, alreadyConfirmed: false });

    const p = await pull(helena);
    expect(de(p, "pantry_items")).toHaveLength(2);
    expect(de(p, "pantry_items")[0]?.data).toMatchObject({ level: "available", purchasedOn: "2026-12-16" });
    expect(de(p, "pantry_movements").map((m) => m.data["reason"])).toEqual(["purchase", "purchase"]);
    expect(de(p, "products").map((x) => x.data["name"]).sort()).toEqual(["Arroz", "Leche"]);
    expect(de(p, "pantry_locations")).toHaveLength(1);
    // En la lista solo queda lo que no se cogió.
    expect(de(p, "shopping_items").map((x) => x.id)).toEqual([a3]);
    expect(de(p, "purchases")[0]?.data).toMatchObject({ totalCents: 600, itemCount: 2, scope: "family" });
    expect(p.activity.some((a) => a.summary.includes("ha terminado la compra (2 productos)"))).toBe(true);
  });

  it("es idempotente: repetir el mismo purchaseId no duplica nada", async () => {
    const { sergio, helena, lst } = await escenario();
    const body = cuerpo(lst);
    await confirmar(sergio, body);
    const otra = await confirmar(sergio, body);
    expect(otra.json()).toMatchObject({ alreadyConfirmed: true, itemCount: 2 });
    expect(de(await pull(helena), "pantry_items")).toHaveLength(2);
    expect(de(await pull(helena), "purchases")).toHaveLength(1);
  });

  it("si el producto ya está en la despensa suma en vez de crear otro; con seguimiento exacto suma cantidad", async () => {
    const { sergio, lst } = await escenario();
    const prod = uuidv7();
    await push(sergio, [alta("products", prod, producto("Yogur", { tracking: "exact" })), alta("shopping_items", uuidv7(), articulo(lst, "Yogur", { productId: prod, quantity: 4, ...marcado(sergio) }))]);
    await confirmar(sergio, cuerpo(lst));
    await push(sergio, [alta("shopping_items", uuidv7(), articulo(lst, "Yogur", { productId: prod, quantity: 6, ...marcado(sergio) }))]);
    await confirmar(sergio, cuerpo(lst));
    const yogures = de(await pull(sergio), "pantry_items").filter((x) => x.data["productId"] === prod);
    expect(yogures).toHaveLength(1);
    expect(yogures[0]?.data["quantity"]).toBe(10);
  });

  it("sin nada marcado da 400; con una lista de otra familia da 403", async () => {
    const { sergio } = await e.crearPareja();
    const vacia = uuidv7();
    await push(sergio, [alta("shopping_lists", vacia, lista)]);
    expect((await confirmar(sergio, cuerpo(vacia))).statusCode).toBe(400);
    const intrusa = await e.crearOtraFamilia();
    expect((await confirmar(intrusa, cuerpo(vacia))).statusCode).toBe(403);
  });

  it("no se puede usar una tienda ni una ubicación de otra familia", async () => {
    const { sergio, lst } = await escenario();
    const ajena = await e.crearOtraFamilia();
    const tiendaAjena = uuidv7(), ubicacionAjena = uuidv7();
    await push(ajena, [alta("stores", tiendaAjena, { name: "X", color: "#000", categoryOrder: [] }), alta("pantry_locations", ubicacionAjena, { name: "X", icon: "x", position: 0 })]);
    expect((await confirmar(sergio, cuerpo(lst, { storeId: tiendaAjena }))).statusCode).toBe(403);
    expect((await confirmar(sergio, cuerpo(lst, { locationId: ubicacionAjena }))).statusCode).toBe(403);
    expect(de(await pull(sergio), "purchases")).toHaveLength(0); // todo o nada
  });

  it("una compra pagada con dinero personal solo la ve quien pagó y no deja actividad", async () => {
    const { sergio, helena, lst } = await escenario();
    const id = uuidv7();
    await confirmar(sergio, cuerpo(lst, { purchaseId: id, paidScope: "personal" }));
    expect(de(await pull(sergio), "purchases")).toHaveLength(1);
    const p = await pull(helena);
    expect(de(p, "purchases")).toHaveLength(0);
    expect(p.activity.some((a) => a.summary.includes("compra"))).toBe(false);
    // Helena tampoco puede «confirmar» sobre ese id para averiguar si existe.
    expect((await confirmar(helena, cuerpo(lst, { purchaseId: id }))).statusCode).toBe(403);
  });

  it("el cliente no puede escribir `purchases` por /sync/push (solo el servidor)", async () => {
    const { sergio } = await e.crearPareja();
    const res = await push(sergio, [alta("purchases", uuidv7(), { listId: null, storeId: null, date: "2026-12-16", totalCents: 1, itemCount: 1, scope: "family" })]);
    expect(res.statusCode).toBe(403);
  });
});

describe("despensa: reglas y privacidad", () => {
  it("regla de reposición: al agotarse un producto con auto_restock se añade a la lista activa, sin duplicar", async () => {
    const { sergio, helena } = await e.crearPareja();
    const lst = uuidv7(), prod = uuidv7(), ubi = uuidv7(), item = uuidv7();
    await push(sergio, [
      alta("shopping_lists", lst, lista), alta("products", prod, producto("Café", { autoRestock: true })),
      alta("pantry_locations", ubi, { name: "Despensa", icon: "cabinet", position: 0 }),
      alta("pantry_items", item, { productId: prod, locationId: ubi, quantity: null, level: "available", unit: null, purchasedOn: null, expiresOn: null }),
    ]);
    expect(de(await pull(helena), "shopping_items")).toHaveLength(0);
    const agotar = (v: number): Cambio => ({ entity: "pantry_items", id: item, op: "upsert", baseVersion: v, data: { productId: prod, locationId: ubi, quantity: null, level: "out", unit: null, purchasedOn: null, expiresOn: null } });
    expect((await push(helena, [agotar(1)])).statusCode).toBe(200);
    const items = de(await pull(sergio), "shopping_items");
    expect(items).toHaveLength(1);
    expect(items[0]?.data).toMatchObject({ name: "Café", productId: prod, listId: lst });
    // Marcarlo «agotado» otra vez no duplica lo ya pendiente.
    await push(helena, [{ ...agotar(2), data: { productId: prod, locationId: ubi, quantity: null, level: "low", unit: null, purchasedOn: null, expiresOn: null } }]);
    expect(de(await pull(sergio), "shopping_items")).toHaveLength(1);
  });

  it("sin auto_restock no se añade nada; con exacto bajo el mínimo sí", async () => {
    const { sergio } = await e.crearPareja();
    const lst = uuidv7(), p1 = uuidv7(), p2 = uuidv7(), ubi = uuidv7();
    await push(sergio, [
      alta("shopping_lists", lst, lista), alta("products", p1, producto("Sal")), alta("products", p2, producto("Pasta", { tracking: "exact", minQuantity: 2, autoRestock: true })),
      alta("pantry_locations", ubi, { name: "Despensa", icon: "cabinet", position: 0 }),
      alta("pantry_items", uuidv7(), { productId: p1, locationId: ubi, quantity: null, level: "out", unit: null, purchasedOn: null, expiresOn: null }),
      alta("pantry_items", uuidv7(), { productId: p2, locationId: ubi, quantity: 1, level: null, unit: "kg", purchasedOn: null, expiresOn: null }),
    ]);
    expect(de(await pull(sergio), "shopping_items").map((x) => x.data["name"])).toEqual(["Pasta"]);
  });

  it("otra familia no ve la despensa ni puede enlazar con sus productos o ubicaciones", async () => {
    const { sergio } = await e.crearPareja();
    const prod = uuidv7(), ubi = uuidv7();
    await push(sergio, [alta("products", prod, producto("Mío")), alta("pantry_locations", ubi, { name: "Nevera", icon: "snow", position: 0 })]);
    const intrusa = await e.crearOtraFamilia();
    expect((await pull(intrusa)).changes).toHaveLength(0);
    const res = await push(intrusa, [alta("pantry_items", uuidv7(), { productId: prod, locationId: ubi, quantity: null, level: "available", unit: null, purchasedOn: null, expiresOn: null })]);
    expect(res.statusCode).toBe(403);
  });

  it("valida la entrada: nivel raro o fecha mal formada dan 400", async () => {
    const { sergio } = await e.crearPareja();
    const prod = uuidv7(), ubi = uuidv7();
    await push(sergio, [alta("products", prod, producto("P")), alta("pantry_locations", ubi, { name: "N", icon: "i", position: 0 })]);
    const base = { productId: prod, locationId: ubi, quantity: null, level: "available", unit: null, purchasedOn: null, expiresOn: null };
    expect((await push(sergio, [alta("pantry_items", uuidv7(), { ...base, level: "mucho" })])).statusCode).toBe(400);
    expect((await push(sergio, [alta("pantry_items", uuidv7(), { ...base, expiresOn: "mañana" })])).statusCode).toBe(400);
  });
});
