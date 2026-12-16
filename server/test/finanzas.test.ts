import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

interface Cambio { entity: string; id: string; op: "upsert" | "delete"; baseVersion: number; data?: Record<string, unknown> }
interface Registro { entity: string; id: string; deletedAt: string | null; data: Record<string, unknown> }
interface Pull { changes: Registro[]; revoked: unknown[]; activity: Array<{ summary: string }> }

const push = (u: Usuario, changes: Cambio[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
async function pull(u: Usuario): Promise<Pull> {
  return (await e.app.inject({ method: "GET", url: "/sync/pull?since=0&limit=500", headers: u.auth })).json() as Pull;
}
const alta = (entity: string, id: string, data: Record<string, unknown>): Cambio => ({ entity, id, op: "upsert", baseVersion: 0, data });
const cuenta = (extra: Record<string, unknown> = {}) => ({
  scope: "personal", name: "Cuenta nómina", type: "checking", institution: "Mi banco", openingBalanceCents: 411015, isLiability: false, includeInNetWorth: true, archived: false, color: "#244C3D", icon: "building.columns", ...extra,
});
const categoria = (extra: Record<string, unknown> = {}) => ({ scope: "personal", name: "Supermercado", parentId: null, kind: "expense", color: "#A8BDA9", icon: "cart", isSystem: false, ...extra });
const mov = (accountId: string, extra: Record<string, unknown> = {}) => ({
  scope: "personal", accountId, type: "expense", amountCents: 4590, adjustmentSign: null, date: "2026-12-16", categoryId: null, description: "Compra", notes: null,
  transferAccountId: null, recurringRuleId: null, familyContributionId: null, isPending: false, ...extra,
});

describe("finanzas personales: privacidad", () => {
  it("lo personal solo lo ve su dueño, también por sync", async () => {
    const { sergio, helena } = await e.crearPareja();
    const a = uuidv7();
    expect((await push(sergio, [alta("fin_accounts", a, cuenta()), alta("fin_categories", uuidv7(), categoria()), alta("fin_transactions", uuidv7(), mov(a))])).statusCode).toBe(200);
    expect((await pull(sergio)).changes).toHaveLength(3);
    expect((await pull(helena)).changes).toHaveLength(0);
  });

  it("no deja rastro en la actividad familiar", async () => {
    const { sergio, helena } = await e.crearPareja();
    const a = uuidv7();
    await push(sergio, [alta("fin_accounts", a, cuenta({ scope: "family", name: "Cuenta común" })), alta("fin_transactions", uuidv7(), mov(a, { scope: "family" }))]);
    expect((await pull(helena)).activity).toEqual([]);
    expect((await pull(sergio)).activity).toEqual([]);
  });

  it("Helena no puede leer, editar ni borrar la cuenta o el movimiento personal de Sergio (403)", async () => {
    const { sergio, helena } = await e.crearPareja();
    const a = uuidv7(); const m = uuidv7();
    await push(sergio, [alta("fin_accounts", a, cuenta()), alta("fin_transactions", m, mov(a))]);
    for (const [entity, id, data] of [["fin_accounts", a, cuenta({ name: "Mía" })], ["fin_transactions", m, mov(a, { amountCents: 1 })]] as const) {
      expect((await push(helena, [{ entity, id, op: "upsert", baseVersion: 1, data }])).statusCode).toBe(403);
      expect((await push(helena, [{ entity, id, op: "delete", baseVersion: 1 }])).statusCode).toBe(403);
    }
  });

  it("un movimiento de Helena no puede colgar de la cuenta personal de Sergio ni de su categoría", async () => {
    const { sergio, helena } = await e.crearPareja();
    const a = uuidv7(); const c = uuidv7();
    await push(sergio, [alta("fin_accounts", a, cuenta()), alta("fin_categories", c, categoria())]);
    expect((await push(helena, [alta("fin_transactions", uuidv7(), mov(a))])).statusCode).toBe(403);
    const propia = uuidv7();
    await push(helena, [alta("fin_accounts", propia, cuenta({ name: "Helena" }))]);
    expect((await push(helena, [alta("fin_transactions", uuidv7(), mov(propia, { categoryId: c }))])).statusCode).toBe(403);
    expect((await push(helena, [alta("fin_transactions", uuidv7(), mov(propia))])).statusCode).toBe(200);
  });

  it("no se mezclan ámbitos: personal con cuenta familiar, familiar con categoría personal, transferencia entre ámbitos", async () => {
    const { sergio } = await e.crearPareja();
    const personal = uuidv7(); const comun = uuidv7(); const catPersonal = uuidv7();
    await push(sergio, [alta("fin_accounts", personal, cuenta()), alta("fin_accounts", comun, cuenta({ scope: "family", name: "Común" })), alta("fin_categories", catPersonal, categoria())]);
    expect((await push(sergio, [alta("fin_transactions", uuidv7(), mov(comun))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("fin_transactions", uuidv7(), mov(comun, { scope: "family", categoryId: catPersonal }))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("fin_transactions", uuidv7(), mov(personal, { type: "transfer", transferAccountId: comun }))])).statusCode).toBe(403);
  });

  it("pasar una cuenta a personal revoca el acceso al otro integrante", async () => {
    const { sergio, helena } = await e.crearPareja();
    const a = uuidv7();
    await push(sergio, [alta("fin_accounts", a, cuenta({ scope: "family" }))]);
    expect((await pull(helena)).changes).toHaveLength(1);
    await push(sergio, [{ entity: "fin_accounts", id: a, op: "upsert", baseVersion: 1, data: cuenta({ scope: "personal" }) }]);
    const p = await pull(helena);
    expect(p.changes.filter((c) => c.deletedAt === null)).toHaveLength(0);
  });
});

describe("finanzas personales: validación", () => {
  it("importes: enteros, no negativos y acotados", async () => {
    const { sergio } = await e.crearPareja();
    const a = uuidv7();
    await push(sergio, [alta("fin_accounts", a, cuenta())]);
    for (const extra of [{ amountCents: -1 }, { amountCents: 10.5 }, { amountCents: 1e13 }, { type: "bruto" }, { date: "16/12/2026" }]) {
      expect((await push(sergio, [alta("fin_transactions", uuidv7(), mov(a, extra))])).statusCode).toBe(400);
    }
    // Una deuda puede tener saldo inicial negativo; un importe de movimiento no.
    expect((await push(sergio, [alta("fin_accounts", uuidv7(), cuenta({ type: "loan", isLiability: true, openingBalanceCents: -100000 }))])).statusCode).toBe(200);
    expect((await push(sergio, [alta("fin_accounts", uuidv7(), cuenta({ openingBalanceCents: 0.5 }))])).statusCode).toBe(400);
    expect((await push(sergio, [alta("fin_accounts", uuidv7(), cuenta({ type: "bitcoin" }))])).statusCode).toBe(400);
  });

  it("transferencias y ajustes: reglas de forma", async () => {
    const { sergio } = await e.crearPareja();
    const a = uuidv7(); const b = uuidv7();
    await push(sergio, [alta("fin_accounts", a, cuenta()), alta("fin_accounts", b, cuenta({ name: "Ahorro", type: "savings" }))]);
    const malos = [
      mov(a, { type: "transfer" }), // sin destino
      mov(a, { type: "transfer", transferAccountId: a }), // a la misma cuenta
      mov(a, { type: "expense", transferAccountId: b }), // destino en un gasto
      mov(a, { type: "adjustment" }), // sin signo
      mov(a, { type: "expense", adjustmentSign: "plus" }), // signo en un gasto
      mov(a, { type: "family_contribution", scope: "family" }), // aportación en ámbito familiar
    ];
    for (const m of malos) expect((await push(sergio, [alta("fin_transactions", uuidv7(), m)])).statusCode).toBe(400);
    expect((await push(sergio, [alta("fin_transactions", uuidv7(), mov(a, { type: "transfer", transferAccountId: b }))])).statusCode).toBe(200);
    expect((await push(sergio, [alta("fin_transactions", uuidv7(), mov(a, { type: "adjustment", adjustmentSign: "minus" }))])).statusCode).toBe(200);
  });

  it("ids de otra familia o inexistentes dan 403", async () => {
    const { sergio } = await e.crearPareja();
    const otra = await e.crearOtraFamilia();
    const ajena = uuidv7();
    await push(otra, [alta("fin_accounts", ajena, cuenta())]);
    expect((await push(sergio, [alta("fin_transactions", uuidv7(), mov(ajena))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("fin_transactions", uuidv7(), mov(uuidv7()))])).statusCode).toBe(403);
  });

  it("subcategorías: el padre debe ser del mismo ámbito", async () => {
    const { sergio } = await e.crearPareja();
    const padre = uuidv7(); const familiar = uuidv7();
    await push(sergio, [alta("fin_categories", padre, categoria()), alta("fin_categories", familiar, categoria({ scope: "family" }))]);
    expect((await push(sergio, [alta("fin_categories", uuidv7(), categoria({ name: "Fruta", parentId: padre }))])).statusCode).toBe(200);
    expect((await push(sergio, [alta("fin_categories", uuidv7(), categoria({ name: "Mala", parentId: familiar }))])).statusCode).toBe(403);
  });
});
