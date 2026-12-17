import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

interface Cambio { entity: string; id: string; op: "upsert" | "delete"; baseVersion: number; data?: Record<string, unknown> }
interface Registro { entity: string; id: string; version: number; serverSeq: number; updatedAt: string; data: Record<string, unknown> }
interface Pull { changes: Registro[]; revoked: unknown[]; activity: Array<{ summary: string; entity: string }>; next: number }

const push = (u: Usuario, changes: Cambio[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
const pull = async (u: Usuario, since = 0) => (await e.app.inject({ method: "GET", url: `/sync/pull?since=${since}&limit=500`, headers: u.auth })).json() as Pull;
const alta = (entity: string, id: string, data: Record<string, unknown>): Cambio => ({ entity, id, op: "upsert", baseVersion: 0, data });
const deseo = (extra: Record<string, unknown> = {}) => ({ type: "product", name: "Cámara instantánea", url: null, approxPriceCents: 12900, size: null, color: null, variant: null, category: null, priority: "high", description: null, addedOn: "2026-12-01", obtained: false, ...extra });
const reserva = (wishId: string, extra: Record<string, unknown> = {}) => ({ wishId, status: "reserved", realPriceCents: null, boughtOn: null, deliverOn: "2027-02-14", privateNotes: "Escondido en el armario", occasion: "anniversary", ...extra });
const plan = (extra: Record<string, unknown> = {}) => ({ title: "Cena japonesa", category: "restaurants", description: null, locationName: null, url: null, budgetCents: 6000, durationMinutes: null, seasons: [], status: "pending", doneOn: null, rating: null, ...extra });

/** Helena pide algo y Sergio lo reserva en secreto. */
async function reservado() {
  const p = await e.crearPareja();
  const wish = uuidv7();
  await push(p.helena, [alta("wishes", wish, deseo())]);
  const antes = await pull(p.helena);
  const id = uuidv7();
  expect((await push(p.sergio, [alta("gift_reservations", id, reserva(wish))])).statusCode).toBe(200);
  return { ...p, wish, id, antes };
}

describe("regalos secretos (docs/PRIVACY.md §4)", () => {
  it("la persona del deseo no recibe nada: ni reserva, ni cambio del deseo, ni actividad", async () => {
    const { helena, wish, antes } = await reservado();
    const despues = await pull(helena, antes.next);
    expect(despues.changes).toEqual([]);
    expect(despues.activity).toEqual([]);
    expect(despues.revoked).toEqual([]);
    const todo = await pull(helena);
    expect(JSON.stringify(todo)).not.toContain("gift_reservations");
    expect(JSON.stringify(todo)).not.toContain("armario");
    const antesDeseo = antes.changes.find((c) => c.id === wish);
    expect(todo.changes.find((c) => c.id === wish)).toEqual(antesDeseo);
  });

  it("quien regala sí la recibe, y no deja actividad para nadie", async () => {
    const { sergio, id } = await reservado();
    const p = await pull(sergio);
    expect(p.changes.find((c) => c.id === id)?.data["privateNotes"]).toBe("Escondido en el armario");
    expect(p.activity.filter((a) => a.entity === "gift_reservations")).toEqual([]);
  });

  it("la otra persona no puede editarla, borrarla ni volverla familiar (403)", async () => {
    const { helena, id, wish } = await reservado();
    for (const c of [{ op: "upsert" as const, data: reserva(wish, { status: "delivered" }) }, { op: "delete" as const }]) {
      expect((await push(helena, [{ entity: "gift_reservations", id, baseVersion: 1, ...c }])).statusCode).toBe(403);
    }
  });

  it("un `scope` familiar enviado por el cliente se ignora: sigue siendo privada", async () => {
    const { sergio, helena, wish } = await reservado();
    const otra = uuidv7();
    await push(sergio, [alta("gift_reservations", otra, { ...reserva(wish), scope: "family" })]);
    expect(JSON.stringify(await pull(helena))).not.toContain(otra);
  });

  it("no se puede reservar un deseo propio", async () => {
    const { helena, wish } = await reservado();
    expect((await push(helena, [alta("gift_reservations", uuidv7(), reserva(wish))])).statusCode).toBe(403);
  });

  it("si se borra el deseo, la reserva se conserva y se puede seguir editando", async () => {
    const { sergio, helena, wish, id } = await reservado();
    expect((await push(helena, [{ entity: "wishes", id: wish, op: "delete", baseVersion: 1 }])).statusCode).toBe(200);
    expect((await push(sergio, [{ entity: "gift_reservations", id, op: "upsert", baseVersion: 1, data: reserva(wish, { status: "bought", realPriceCents: 11900 }) }])).statusCode).toBe(200);
  });

  it("cada persona reserva a la otra sin ver lo de la otra", async () => {
    const { sergio, helena, id } = await reservado();
    const suyo = uuidv7(); const suReserva = uuidv7();
    await push(sergio, [alta("wishes", suyo, deseo({ name: "Botas" }))]);
    await push(helena, [alta("gift_reservations", suReserva, reserva(suyo))]);
    expect(JSON.stringify(await pull(sergio))).not.toContain(suReserva);
    expect(JSON.stringify(await pull(helena))).not.toContain(id);
  });
});

describe("deseos y planes", () => {
  it("un deseo solo lo edita su dueño; el enlace debe ser web", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(helena, [alta("wishes", id, deseo())]);
    expect((await push(sergio, [{ entity: "wishes", id, op: "upsert", baseVersion: 1, data: deseo({ name: "Otra" }) }])).statusCode).toBe(403);
    expect((await push(helena, [alta("wishes", uuidv7(), deseo({ url: "javascript:alert(1)" }))])).statusCode).toBe(400);
  });

  it("los dos editan un plan; cada favorito es de quien lo marca; otra familia no ve nada", async () => {
    const { sergio, helena } = await e.crearPareja();
    const otra = await e.crearOtraFamilia();
    const p = uuidv7(); const fav = uuidv7(); const col = uuidv7();
    expect((await push(sergio, [alta("plans", p, plan()), alta("plan_favorites", fav, { planId: p }), alta("plan_collections", col, { name: "Lluvia", icon: "cloud.rain" }), alta("plan_collection_items", uuidv7(), { collectionId: col, planId: p })])).statusCode).toBe(200);
    expect((await push(helena, [{ entity: "plans", id: p, op: "upsert", baseVersion: 1, data: plan({ status: "done", doneOn: "2026-12-17", rating: 5, seasons: ["winter"] }) }])).statusCode).toBe(200);
    expect((await push(helena, [{ entity: "plan_favorites", id: fav, op: "delete", baseVersion: 1 }])).statusCode).toBe(403);
    expect((await pull(otra)).changes).toEqual([]);
    expect((await push(otra, [alta("plan_favorites", uuidv7(), { planId: p })])).statusCode).toBe(403);
  });
});
