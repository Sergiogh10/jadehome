import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

interface Cambio { entity: string; id: string; op: "upsert" | "delete"; baseVersion: number; data?: Record<string, unknown> }
interface Pull {
  changes: Array<{ entity: string; id: string; version: number; ownerId: string; data: Record<string, unknown> }>;
  activity: Array<{ summary: string }>;
  next: number;
}

const push = (u: Usuario, changes: Cambio[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
async function pull(u: Usuario, since = 0): Promise<Pull> {
  const res = await e.app.inject({ method: "GET", url: `/sync/pull?since=${since}&limit=500`, headers: u.auth });
  expect(res.statusCode).toBe(200);
  return res.json() as Pull;
}
const alta = (entity: string, id: string, data: Record<string, unknown>): Cambio => ({ entity, id, op: "upsert", baseVersion: 0, data });

const lista = (name = "La compra") => ({ name, storeId: null, status: "active", archivedAt: null });
const articulo = (listId: string, name: string, extra: Record<string, unknown> = {}) => ({
  listId, productId: null, name, quantity: 2, unit: "ud", category: "Fruta", notes: null, priceCents: null, checkedBy: null, checkedAt: null, position: 0, ...extra,
});
const producto = (name: string) => ({
  name, brand: null, barcode: "8410000000017", category: "Lácteos", defaultUnit: "l", tracking: "simple", minQuantity: null,
  usualPriceCents: 95, defaultLocationId: null, autoRestock: true,
});

describe("compra: flujo básico", () => {
  it("lo que añade Sergio lo recibe Helena, con quién lo añadió (ownerId)", async () => {
    const { sergio, helena } = await e.crearPareja();
    const tienda = uuidv7(), lst = uuidv7(), it1 = uuidv7(), prod = uuidv7();
    const res = await push(sergio, [
      alta("stores", tienda, { name: "Mercadona", color: "#3E8E6B", categoryOrder: ["Fruta", "Lácteos"] }),
      alta("products", prod, producto("Leche entera")),
      alta("shopping_lists", lst, { ...lista(), storeId: tienda }),
      alta("shopping_items", it1, articulo(lst, "Manzanas", { productId: prod })),
    ]);
    expect(res.statusCode).toBe(200);
    const p = await pull(helena);
    expect(p.changes.map((c) => c.entity).sort()).toEqual(["products", "shopping_items", "shopping_lists", "stores"]);
    const item = p.changes.find((c) => c.entity === "shopping_items");
    expect(item).toMatchObject({ ownerId: sergio.userId, data: { name: "Manzanas", quantity: 2, listId: lst, productId: prod } });
    expect(p.changes.find((c) => c.entity === "stores")?.data["categoryOrder"]).toEqual(["Fruta", "Lácteos"]);
  });

  it("Helena marca un artículo de Sergio: queda quién lo compró y se sube la versión", async () => {
    const { sergio, helena } = await e.crearPareja();
    const lst = uuidv7(), it1 = uuidv7();
    await push(sergio, [alta("shopping_lists", lst, lista()), alta("shopping_items", it1, articulo(lst, "Pan"))]);
    const marcado = articulo(lst, "Pan", { checkedBy: helena.userId, checkedAt: new Date().toISOString() });
    const res = await push(helena, [{ entity: "shopping_items", id: it1, op: "upsert", baseVersion: 1, data: marcado }]);
    expect(res.statusCode).toBe(200);
    const visto = (await pull(sergio)).changes.find((c) => c.id === it1);
    expect(visto).toMatchObject({ version: 2, ownerId: sergio.userId, data: { checkedBy: helena.userId } });
  });

  it("el ámbito siempre es familiar aunque el cliente intente otra cosa", async () => {
    const { sergio, helena } = await e.crearPareja();
    const lst = uuidv7();
    await push(sergio, [alta("shopping_lists", lst, { ...lista(), scope: "personal" })]);
    expect((await pull(helena)).changes.map((c) => c.id)).toEqual([lst]);
  });

  it("marcar y desmarcar artículos no llena la actividad; crear sí deja un evento", async () => {
    const { sergio, helena } = await e.crearPareja();
    const lst = uuidv7(), it1 = uuidv7();
    await push(sergio, [alta("shopping_lists", lst, lista()), alta("shopping_items", it1, articulo(lst, "Leche"))]);
    const antes = (await pull(helena)).activity.length;
    await push(helena, [{ entity: "shopping_items", id: it1, op: "upsert", baseVersion: 1, data: articulo(lst, "Leche", { checkedBy: helena.userId, checkedAt: new Date().toISOString() }) }]);
    expect((await pull(helena)).activity.length).toBe(antes);
    expect((await pull(helena)).activity.some((a) => a.summary.includes("Leche"))).toBe(true);
  });

  it("valida la entrada: cantidades negativas, listId que no es UUID o nombre vacío dan 400", async () => {
    const { sergio } = await e.crearPareja();
    const lst = uuidv7();
    await push(sergio, [alta("shopping_lists", lst, lista())]);
    expect((await push(sergio, [alta("shopping_items", uuidv7(), articulo(lst, "x", { quantity: -1 }))])).statusCode).toBe(400);
    expect((await push(sergio, [alta("shopping_items", uuidv7(), articulo("no-uuid", "x"))])).statusCode).toBe(400);
    expect((await push(sergio, [alta("shopping_items", uuidv7(), articulo(lst, ""))])).statusCode).toBe(400);
  });
});

describe("compra: privacidad y aislamiento entre familias", () => {
  it("otra familia no ve nada de la compra", async () => {
    const { sergio } = await e.crearPareja();
    const lst = uuidv7();
    await push(sergio, [alta("shopping_lists", lst, lista()), alta("shopping_items", uuidv7(), articulo(lst, "Secreto"))]);
    const intrusa = await e.crearOtraFamilia();
    expect((await pull(intrusa)).changes).toHaveLength(0);
    expect((await pull(intrusa)).activity).toHaveLength(0);
  });

  it("no se puede colgar un artículo de la lista de otra familia (403) ni escribir sobre su id", async () => {
    const { sergio } = await e.crearPareja();
    const lst = uuidv7();
    await push(sergio, [alta("shopping_lists", lst, lista())]);
    const intrusa = await e.crearOtraFamilia();
    expect((await push(intrusa, [alta("shopping_items", uuidv7(), articulo(lst, "Intruso"))])).statusCode).toBe(403);
    expect((await push(intrusa, [{ entity: "shopping_lists", id: lst, op: "upsert", baseVersion: 1, data: lista("Mía") }])).statusCode).toBe(403);
    expect((await pull(sergio)).changes.find((c) => c.id === lst)?.data["name"]).toBe("La compra");
  });

  it("no se puede enlazar un producto, tienda o `checkedBy` de otra familia", async () => {
    const { sergio } = await e.crearPareja();
    const ajeno = await e.crearOtraFamilia();
    const prodAjeno = uuidv7(), tiendaAjena = uuidv7();
    await push(ajeno, [alta("products", prodAjeno, producto("Ajeno")), alta("stores", tiendaAjena, { name: "Ajena", color: "#000", categoryOrder: [] })]);
    const lst = uuidv7();
    expect((await push(sergio, [alta("shopping_lists", lst, { ...lista(), storeId: tiendaAjena })])).statusCode).toBe(403);
    await push(sergio, [alta("shopping_lists", lst, lista())]);
    expect((await push(sergio, [alta("shopping_items", uuidv7(), articulo(lst, "x", { productId: prodAjeno }))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("shopping_items", uuidv7(), articulo(lst, "x", { checkedBy: ajeno.userId, checkedAt: new Date().toISOString() }))])).statusCode).toBe(403);
  });

  it("un lote con una relación inválida no guarda nada (todo o nada)", async () => {
    const { sergio } = await e.crearPareja();
    const ok = uuidv7();
    const res = await push(sergio, [alta("shopping_lists", ok, lista()), alta("shopping_items", uuidv7(), articulo(uuidv7(), "huérfano"))]);
    expect(res.statusCode).toBe(403);
    expect((await pull(sergio)).changes).toHaveLength(0);
  });
});
