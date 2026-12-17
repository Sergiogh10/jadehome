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

describe("viajes", () => {
  const viaje = (participantIds: string[]) => ({ title: "Japón", status: "planning", startDate: "2027-04-02", endDate: "2027-04-16", budgetCents: 420000, participantIds, countryCodes: ["JP"], notes: null });
  const reservaVuelo = (tripId: string) => ({ tripId, type: "flight", provider: "Aerolínea", locator: "K7Q2XA", startsAt: "2027-04-02T12:30", endsAt: null, fromPlace: "MAD", toPlace: "HND", costCents: 142000, paid: true, confirmed: true, notes: null });

  it("el localizador viaja en claro pero se guarda cifrado", async () => {
    const { sergio, helena } = await e.crearPareja();
    const t = uuidv7(); const b = uuidv7();
    expect((await push(sergio, [alta("trips", t, viaje([sergio.userId, helena.userId])), alta("bookings", b, reservaVuelo(t))])).statusCode).toBe(200);
    expect((await pull(helena)).changes.find((c) => c.id === b)?.data["locator"]).toBe("K7Q2XA");
    const [filas] = await e.pool.query("SELECT locator_enc FROM bookings");
    const [fila] = filas as Array<{ locator_enc: Buffer }>;
    expect(fila?.locator_enc.length).toBeGreaterThan(28);
    expect(fila?.locator_enc.toString("latin1")).not.toContain("K7Q2XA");
  });

  it("no se cuelga nada de un viaje ajeno ni se enlaza un gasto personal", async () => {
    const { sergio } = await e.crearPareja();
    const intrusa = await e.crearOtraFamilia();
    const t = uuidv7(); const cuenta = uuidv7(); const gasto = uuidv7();
    await push(sergio, [
      alta("trips", t, viaje([sergio.userId])),
      alta("fin_accounts", cuenta, { scope: "personal", name: "Mía", type: "checking", institution: null, openingBalanceCents: 0, isLiability: false, includeInNetWorth: true, archived: false, color: "#244C3D", icon: "building.columns" }),
      alta("fin_transactions", gasto, { scope: "personal", accountId: cuenta, type: "expense", amountCents: 1000, adjustmentSign: null, date: "2027-01-01", categoryId: null, description: null, notes: null, transferAccountId: null, recurringRuleId: null, familyContributionId: null, isPending: false }),
    ]);
    expect((await pull(sergio)).changes.some((c) => c.id === gasto)).toBe(true);
    expect((await push(intrusa, [alta("packing_items", uuidv7(), { tripId: t, name: "Gorro", assigneeId: null, packed: false })])).statusCode).toBe(403);
    expect((await push(sergio, [alta("entity_links", uuidv7(), { fromEntity: "fin_transactions", fromId: gasto, toEntity: "trips", toId: t, relation: "expense_of" })])).statusCode).toBe(403);
  });
});
