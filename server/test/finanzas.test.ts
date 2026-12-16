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

const regla = (accountId: string, extra: Record<string, unknown> = {}) => ({
  scope: "personal", accountId, type: "expense", amountCents: 3990, categoryId: null, transferAccountId: null, description: "Gimnasio",
  rrule: "FREQ=MONTHLY", nextDate: "2027-01-05", autoCreate: true, endDate: null, ...extra,
});
const presupuesto = (categoryId: string, extra: Record<string, unknown> = {}) => ({ scope: "personal", period: "monthly", categoryId, amountCents: 40000, startsOn: "2026-12-01", rollover: false, ...extra });
const objetivo = (extra: Record<string, unknown> = {}) => ({
  scope: "personal", name: "Bici de gravel", targetCents: 180000, targetDate: "2027-06-01", icon: "bicycle", color: "#CDEB9B", linkedAccountId: null, status: "active", achievedAt: null, ...extra,
});

describe("finanzas 4B: recurrentes, presupuestos y objetivos", () => {
  it("son personales: Helena no los ve ni los toca", async () => {
    const { sergio, helena } = await e.crearPareja();
    const a = uuidv7(); const c = uuidv7(); const r = uuidv7(); const b = uuidv7(); const g = uuidv7(); const ap = uuidv7();
    expect((await push(sergio, [
      alta("fin_accounts", a, cuenta()), alta("fin_categories", c, categoria()), alta("fin_recurring_rules", r, regla(a)), alta("fin_budgets", b, presupuesto(c)),
      alta("fin_goals", g, objetivo()), alta("fin_goal_contributions", ap, { scope: "personal", goalId: g, amountCents: 5000, date: "2026-12-16", transactionId: null }),
    ])).statusCode).toBe(200);
    expect((await pull(sergio)).changes).toHaveLength(6);
    expect((await pull(helena)).changes).toHaveLength(0);
    for (const [entity, id, data] of [["fin_recurring_rules", r, regla(a, { amountCents: 1 })], ["fin_budgets", b, presupuesto(c, { amountCents: 1 })], ["fin_goals", g, objetivo({ name: "Mía" })]] as const) {
      expect((await push(helena, [{ entity, id, op: "upsert", baseVersion: 1, data }])).statusCode).toBe(403);
    }
    expect((await push(helena, [alta("fin_goal_contributions", uuidv7(), { scope: "personal", goalId: g, amountCents: 100, date: "2026-12-16", transactionId: null })])).statusCode).toBe(403);
  });

  it("no cuelgan de cuentas, categorías, objetivos o movimientos de otro ámbito o de otra persona", async () => {
    const { sergio, helena } = await e.crearPareja();
    const a = uuidv7(); const c = uuidv7(); const comun = uuidv7(); const g = uuidv7();
    await push(sergio, [alta("fin_accounts", a, cuenta()), alta("fin_categories", c, categoria()), alta("fin_accounts", comun, cuenta({ scope: "family", name: "Común" })), alta("fin_goals", g, objetivo())]);
    expect((await push(helena, [alta("fin_recurring_rules", uuidv7(), regla(a))])).statusCode).toBe(403);
    expect((await push(helena, [alta("fin_budgets", uuidv7(), presupuesto(c))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("fin_recurring_rules", uuidv7(), regla(comun))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("fin_goals", uuidv7(), objetivo({ linkedAccountId: comun }))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("fin_goals", uuidv7(), objetivo({ linkedAccountId: a }))])).statusCode).toBe(200);
    expect((await push(sergio, [alta("fin_goal_contributions", uuidv7(), { scope: "family", goalId: g, amountCents: 100, date: "2026-12-16", transactionId: null })])).statusCode).toBe(403);
  });

  it("no dejan rastro en la actividad", async () => {
    const { sergio, helena } = await e.crearPareja();
    const a = uuidv7();
    await push(sergio, [alta("fin_accounts", a, cuenta({ scope: "family" })), alta("fin_goals", uuidv7(), objetivo({ scope: "family" })), alta("fin_recurring_rules", uuidv7(), regla(a, { scope: "family" }))]);
    expect((await pull(helena)).activity).toEqual([]);
  });

  it("valida recurrentes: importe, transferencia, fecha final y rrule", async () => {
    const { sergio } = await e.crearPareja();
    const a = uuidv7(); const b = uuidv7();
    await push(sergio, [alta("fin_accounts", a, cuenta()), alta("fin_accounts", b, cuenta({ name: "B" }))]);
    for (const extra of [{ amountCents: 0 }, { amountCents: -5 }, { type: "transfer" }, { type: "transfer", transferAccountId: a }, { transferAccountId: b }, { endDate: "2026-01-01" }, { rrule: " " }, { type: "adjustment" }]) {
      expect((await push(sergio, [alta("fin_recurring_rules", uuidv7(), regla(a, extra))])).statusCode).toBe(400);
    }
    expect((await push(sergio, [alta("fin_recurring_rules", uuidv7(), regla(a, { type: "transfer", transferAccountId: b }))])).statusCode).toBe(200);
  });

  it("valida presupuestos y objetivos", async () => {
    const { sergio } = await e.crearPareja();
    const c = uuidv7();
    await push(sergio, [alta("fin_categories", c, categoria())]);
    for (const extra of [{ period: "weekly" }, { amountCents: -1 }, { startsOn: "ayer" }]) expect((await push(sergio, [alta("fin_budgets", uuidv7(), presupuesto(c, extra))])).statusCode).toBe(400);
    for (const extra of [{ targetCents: 0 }, { name: " " }, { status: "soñado" }, { targetDate: "pronto" }]) expect((await push(sergio, [alta("fin_goals", uuidv7(), objetivo(extra))])).statusCode).toBe(400);
    const g = uuidv7();
    await push(sergio, [alta("fin_goals", g, objetivo())]);
    expect((await push(sergio, [alta("fin_goal_contributions", uuidv7(), { scope: "personal", goalId: g, amountCents: 0, date: "2026-12-16", transactionId: null })])).statusCode).toBe(400);
    expect((await push(sergio, [alta("fin_goal_contributions", uuidv7(), { scope: "personal", goalId: g, amountCents: -2500, date: "2026-12-16", transactionId: null })])).statusCode).toBe(200); // retirada
    expect((await push(sergio, [alta("fin_goal_contributions", uuidv7(), { scope: "personal", goalId: uuidv7(), amountCents: 100, date: "2026-12-16", transactionId: null })])).statusCode).toBe(403);
  });
});

describe("finanzas 4C: valoraciones y suscripciones", () => {
  const sub = (extra: Record<string, unknown> = {}) => ({
    scope: "personal", name: "Netflix", amountCents: 1299, billingCycle: "monthly", nextRenewal: "2027-01-10", paymentAccountId: null, paymentMethodLabel: null,
    categoryId: null, status: "active", trialEndsOn: null, manageUrl: null, remindDaysBefore: 3, notes: null, ...extra,
  });

  it("personales: Helena no las ve ni las toca; no cuelgan de lo ajeno ni de otro ámbito", async () => {
    const { sergio, helena } = await e.crearPareja();
    const a = uuidv7(); const v = uuidv7(); const s = uuidv7(); const h = uuidv7(); const comun = uuidv7();
    expect((await push(sergio, [
      alta("fin_accounts", a, cuenta({ type: "investment" })), alta("fin_accounts", comun, cuenta({ scope: "family", name: "Común" })),
      alta("fin_valuations", v, { scope: "personal", accountId: a, date: "2026-12-01", valueCents: 500000 }),
      alta("subscriptions", s, sub()), alta("subscription_price_history", h, { scope: "personal", subscriptionId: s, amountCents: 999, effectiveFrom: "2026-01-01" }),
    ])).statusCode).toBe(200);
    expect((await pull(helena)).changes.map((c: { entity: string }) => c.entity)).toEqual(["fin_accounts"]); // solo la cuenta familiar
    expect((await push(helena, [{ entity: "subscriptions", id: s, op: "upsert", baseVersion: 1, data: sub({ name: "Mía" }) }])).statusCode).toBe(403);
    expect((await push(helena, [alta("fin_valuations", uuidv7(), { scope: "personal", accountId: a, date: "2026-12-02", valueCents: 1 })])).statusCode).toBe(403);
    expect((await push(helena, [alta("subscription_price_history", uuidv7(), { scope: "personal", subscriptionId: s, amountCents: 1, effectiveFrom: "2026-12-02" })])).statusCode).toBe(403);
    expect((await push(sergio, [alta("subscriptions", uuidv7(), sub({ paymentAccountId: comun }))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("subscriptions", uuidv7(), sub({ billingCycle: "cada luna" }))])).statusCode).toBe(400);
  });

  it("una suscripción familiar la ven los dos y no genera actividad", async () => {
    const { sergio, helena } = await e.crearPareja();
    expect((await push(sergio, [alta("subscriptions", uuidv7(), sub({ scope: "family", name: "Disney+" }))])).statusCode).toBe(200);
    expect((await pull(helena)).changes).toHaveLength(1);
    const entidades = (await pull(helena)).changes.map((c: { entity: string }) => c.entity);
    expect(entidades).not.toContain("activity_events");
  });
});
