import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

interface Cambio { entity: string; id: string; op: "upsert" | "delete"; baseVersion: number; data?: Record<string, unknown> }
interface Pull { changes: Array<{ entity: string; id: string; ownerId: string }>; activity: unknown[] }

const push = (u: Usuario, changes: Cambio[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
const pull = async (u: Usuario) => (await e.app.inject({ method: "GET", url: "/sync/pull?since=0&limit=500", headers: u.auth })).json() as Pull;
const alta = (entity: string, id: string, data: Record<string, unknown>): Cambio => ({ entity, id, op: "upsert", baseVersion: 0, data });
const cuenta = (scope: "personal" | "family") => ({ scope, name: "Común", type: "checking", institution: null, openingBalanceCents: 0, isLiability: false, includeInNetWorth: true, archived: false, color: "#244C3D", icon: "building.columns" });
const aporte = (toAccountId: string, extra: Record<string, unknown> = {}) => ({ amountCents: 90000, date: "2026-12-01", toAccountId, notes: null, ...extra });

async function conCuentaComun() {
  const p = await e.crearPareja();
  const comun = uuidv7();
  await push(p.sergio, [alta("fin_accounts", comun, cuenta("family"))]);
  return { ...p, comun };
}

describe("dinero común", () => {
  it("los dos ven la aportación, sin rastro en la actividad", async () => {
    const { sergio, helena, comun } = await conCuentaComun();
    const id = uuidv7();
    expect((await push(sergio, [alta("fam_contributions", id, aporte(comun))])).statusCode).toBe(200);
    const visto = await pull(helena);
    expect(visto.changes.find((c) => c.id === id)?.ownerId).toBe(sergio.userId);
    expect(visto.activity).toEqual([]);
  });

  it("solo quien aporta puede editar o borrar su aportación (403)", async () => {
    const { sergio, helena, comun } = await conCuentaComun();
    const id = uuidv7();
    await push(sergio, [alta("fam_contributions", id, aporte(comun))]);
    expect((await push(helena, [{ entity: "fam_contributions", id, op: "upsert", baseVersion: 1, data: aporte(comun, { amountCents: 1 }) }])).statusCode).toBe(403);
    expect((await push(helena, [{ entity: "fam_contributions", id, op: "delete", baseVersion: 1 }])).statusCode).toBe(403);
    expect((await push(sergio, [{ entity: "fam_contributions", id, op: "delete", baseVersion: 1 }])).statusCode).toBe(200);
  });

  it("no se puede colgar de una cuenta personal, ni propia ni ajena", async () => {
    const { sergio, helena } = await e.crearPareja();
    const privada = uuidv7();
    await push(sergio, [alta("fin_accounts", privada, cuenta("personal"))]);
    const prestamo = { accountId: privada, principalCents: 100, interestRateBp: 250, termMonths: 12, startDate: "2026-01-01", monthlyPaymentCents: 10, lender: null };
    for (const u of [sergio, helena]) {
      expect((await push(u, [alta("fam_contributions", uuidv7(), aporte(privada))])).statusCode).toBe(403);
      expect((await push(u, [alta("fam_liabilities_meta", uuidv7(), prestamo)])).statusCode).toBe(403);
    }
  });

  it("seguros y suministros los edita cualquiera de los dos y otra familia no los ve", async () => {
    const { sergio, helena } = await e.crearPareja();
    const otra = await e.crearOtraFamilia();
    const seguro = uuidv7();
    const datos = { type: "home", provider: "Aseguradora", premiumCents: 31200, billingCycle: "yearly", renewalDate: "2027-01-02", coverageNotes: null };
    await push(sergio, [alta("fam_insurances", seguro, datos), alta("fam_utilities", uuidv7(), { type: "electricity", provider: "Luz", avgAmountCents: 6400, billingCycle: "monthly" })]);
    expect((await push(helena, [{ entity: "fam_insurances", id: seguro, op: "upsert", baseVersion: 1, data: { ...datos, premiumCents: 30000 } }])).statusCode).toBe(200);
    expect((await pull(otra)).changes).toHaveLength(0);
  });

  it("importes no válidos se rechazan", async () => {
    const { sergio, comun } = await conCuentaComun();
    for (const amountCents of [0, -5, 1.5]) {
      expect((await push(sergio, [alta("fam_contributions", uuidv7(), aporte(comun, { amountCents }))])).statusCode).toBe(400);
    }
  });
});
