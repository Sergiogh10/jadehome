import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

interface Cambio { entity: string; id: string; op: "upsert" | "delete"; baseVersion: number; data?: Record<string, unknown> }
interface Pull { changes: Array<{ entity: string; id: string; data: Record<string, unknown> }>; activity: Array<{ summary: string }> }

const push = (u: Usuario, changes: Cambio[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
const pull = async (u: Usuario) => (await e.app.inject({ method: "GET", url: "/sync/pull?since=0&limit=500", headers: u.auth })).json() as Pull;
const alta = (entity: string, id: string, data: Record<string, unknown>): Cambio => ({ entity, id, op: "upsert", baseVersion: 0, data });
const visita = (userIds: string[], extra: Record<string, unknown> = {}) => ({ countryCode: "IS", userIds, firstVisitOn: "2021-09-10", source: "manual", ...extra });
const destino = { countryCode: "PE", region: null, priority: "high", seasons: ["spring"], budgetCents: 300000, notes: null };

describe("pasaporte", () => {
  it("la visita la ven los dos y deja actividad con el nombre del país", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    expect((await push(sergio, [alta("country_visits", id, visita([sergio.userId, helena.userId]))])).statusCode).toBe(200);
    const p = await pull(helena);
    expect(p.changes.find((c) => c.id === id)?.data["userIds"]).toEqual([sergio.userId, helena.userId]);
    expect(p.activity.some((a) => a.summary.includes("Islandia"))).toBe(true);
  });

  it("rechaza códigos de país mal formados y personas de otra familia", async () => {
    const { sergio } = await e.crearPareja();
    const intrusa = await e.crearOtraFamilia();
    expect((await push(sergio, [alta("country_visits", uuidv7(), visita([sergio.userId], { countryCode: "Islandia" }))])).statusCode).toBe(400);
    expect((await push(sergio, [alta("country_visits", uuidv7(), visita([intrusa.userId]))])).statusCode).toBe(403);
  });

  it("Escocia se admite como parche propio", async () => {
    const { sergio } = await e.crearPareja();
    const res = await push(sergio, [alta("patches", uuidv7(), { countryCode: "GB-SCT", physicalStatus: "pending", obtainedOn: null, notes: null })]);
    expect(res.statusCode).toBe(200);
  });

  it("cada persona tiene su preferencia y no puede cambiar la de la otra (403)", async () => {
    const { sergio, helena } = await e.crearPareja();
    const d = uuidv7(); const pref = uuidv7();
    await push(sergio, [alta("dream_destinations", d, destino), alta("dream_destination_prefs", pref, { destinationId: d, interest: "love" })]);
    expect((await pull(helena)).changes.some((c) => c.id === pref)).toBe(true);
    const res = await push(helena, [{ entity: "dream_destination_prefs", id: pref, op: "upsert", baseVersion: 1, data: { destinationId: d, interest: "maybe" } }]);
    expect(res.statusCode).toBe(403);
  });

  it("otra familia no ve nada ni puede colgar preferencias de un destino ajeno", async () => {
    const { sergio } = await e.crearPareja();
    const intrusa = await e.crearOtraFamilia();
    const d = uuidv7();
    await push(sergio, [alta("dream_destinations", d, destino), alta("country_visits", uuidv7(), visita([sergio.userId]))]);
    expect((await pull(intrusa)).changes).toEqual([]);
    expect((await push(intrusa, [alta("dream_destination_prefs", uuidv7(), { destinationId: d, interest: "like" })])).statusCode).toBe(403);
  });
});
