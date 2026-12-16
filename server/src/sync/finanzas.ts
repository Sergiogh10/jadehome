import { and, eq, or } from "drizzle-orm";
import { z } from "zod";
import { finAccounts, finBudgets, finCategories, finGoalContributions, finGoals, finRecurringRules, finTransactions, finValuations, subscriptionPriceHistory, subscriptions } from "../db/schema.js";
import type { Ejecutor, Viewer } from "../db/types.js";
import { prohibido } from "../lib/errors.js";
import { definirEntidad } from "./entidades.js";
import type { Scope } from "./entidades.js";

// Finanzas (docs/DATA_MODEL.md §3, docs/PHASE4_PLAN.md). Cada registro es personal o familiar, y TODO lo que
// enlaza debe tener su mismo ámbito: un movimiento personal nunca cuelga de una cuenta familiar ni al revés,
// y nunca de lo personal de otra persona. La actividad familiar no lleva nada de aquí (importes).

const texto = (max: number) => z.string().trim().min(1).max(max);
const opc = (max: number) => z.string().trim().max(max).nullish();
const vacioANulo = (s: string | null | undefined): string | null => (s && s.length > 0 ? s : null);
const nulo = <T>(v: T | null | undefined): T | null => v ?? null;
const ambito = z.enum(["personal", "family"]);
const ambitoDe = (v: unknown): Scope => (v === "family" ? "family" : "personal");
/** Importe en céntimos enteros: hasta 10.000 millones de euros, por seguridad frente a datos absurdos. */
const importe = z.number().int().min(0).max(1_000_000_000_000);
const saldoInicial = z.number().int().min(-1_000_000_000_000).max(1_000_000_000_000);

type TablaFin = typeof finAccounts | typeof finCategories | typeof finTransactions;

/** El registro enlazado existe en la familia, es visible para quien escribe y tiene exactamente el mismo ámbito. */
async function exigirMismoAmbito(tx: Ejecutor, tabla: TablaFin, viewer: Viewer, id: string | null | undefined, ambitoPropio: Scope): Promise<void> {
  if (!id) return;
  const [f] = await tx
    .select({ scope: tabla.scope })
    .from(tabla)
    .where(and(eq(tabla.id, id), eq(tabla.familyId, viewer.familyId), or(eq(tabla.scope, "family"), eq(tabla.ownerId, viewer.userId))))
    .limit(1);
  if (!f || f.scope !== ambitoPropio) throw prohibido(); // no se distingue «no existe» de «es de otra persona»
}

const TIPOS_CUENTA = ["checking", "cash", "savings", "investment", "fund", "deposit", "loan", "debt", "other_asset"] as const;
type TipoCuenta = (typeof TIPOS_CUENTA)[number];

export const cuentas = definirEntidad({
  nombre: "fin_accounts",
  tabla: finAccounts,
  scopeFijo: null,
  actividad: "nunca",
  schema: z.object({
    scope: ambito,
    name: texto(80),
    type: z.enum(TIPOS_CUENTA),
    institution: opc(80),
    openingBalanceCents: saldoInicial,
    isLiability: z.boolean(),
    includeInNetWorth: z.boolean(),
    archived: z.boolean(),
    color: texto(16),
    icon: texto(40),
  }),
  aColumnas: (d) => ({
    name: d.name, type: d.type, institution: vacioANulo(d.institution), openingBalanceCents: d.openingBalanceCents,
    isLiability: d.isLiability, includeInNetWorth: d.includeInNetWorth, archived: d.archived, color: d.color, icon: d.icon,
  }),
  aDatos: (f) => ({
    scope: ambitoDe(f["scope"]), name: String(f["name"]), type: f["type"] as TipoCuenta, institution: nulo(f["institution"] as string | null),
    openingBalanceCents: Number(f["openingBalanceCents"]), isLiability: Boolean(f["isLiability"]), includeInNetWorth: Boolean(f["includeInNetWorth"]),
    archived: Boolean(f["archived"]), color: String(f["color"]), icon: String(f["icon"]),
  }),
  descripcion: (d) => `la cuenta «${d.name}»`,
});

export const categoriasFin = definirEntidad({
  nombre: "fin_categories",
  tabla: finCategories,
  scopeFijo: null,
  actividad: "nunca",
  schema: z.object({
    scope: ambito,
    name: texto(60),
    parentId: z.uuid().nullish(),
    kind: z.enum(["income", "expense"]),
    color: texto(16),
    icon: texto(40),
    isSystem: z.boolean(),
  }),
  aColumnas: (d) => ({ name: d.name, parentId: nulo(d.parentId), kind: d.kind, color: d.color, icon: d.icon, isSystem: d.isSystem }),
  aDatos: (f) => ({
    scope: ambitoDe(f["scope"]), name: String(f["name"]), parentId: nulo(f["parentId"] as string | null), kind: f["kind"] as "income" | "expense",
    color: String(f["color"]), icon: String(f["icon"]), isSystem: Boolean(f["isSystem"]),
  }),
  descripcion: (d) => `la categoría «${d.name}»`,
  async validarRelaciones(tx, v, d) {
    await exigirMismoAmbito(tx, finCategories, v, d.parentId, d.scope);
  },
});

const TIPOS_MOV = ["income", "expense", "transfer", "adjustment", "family_contribution"] as const;
type TipoMov = (typeof TIPOS_MOV)[number];

const movimiento = z
  .object({
    scope: ambito,
    accountId: z.uuid(),
    type: z.enum(TIPOS_MOV),
    amountCents: importe,
    adjustmentSign: z.enum(["plus", "minus"]).nullish(),
    date: z.iso.date(),
    categoryId: z.uuid().nullish(),
    description: opc(160),
    notes: opc(1000),
    transferAccountId: z.uuid().nullish(),
    recurringRuleId: z.uuid().nullish(),
    familyContributionId: z.uuid().nullish(),
    isPending: z.boolean(),
  })
  .refine((d) => d.type !== "transfer" || (!!d.transferAccountId && d.transferAccountId !== d.accountId), "Una transferencia necesita otra cuenta distinta.")
  .refine((d) => d.type === "transfer" || !d.transferAccountId, "Solo las transferencias llevan cuenta de destino.")
  .refine((d) => d.type !== "adjustment" || !!d.adjustmentSign, "Un ajuste necesita signo.")
  .refine((d) => d.type === "adjustment" || !d.adjustmentSign, "Solo los ajustes llevan signo.")
  .refine((d) => d.type !== "transfer" && d.type !== "adjustment" ? true : !d.categoryId, "Las transferencias y los ajustes no llevan categoría.")
  // Una aportación a la cuenta común solo existe en una cuenta personal (el registro familiar no sabe de qué cuenta salió).
  .refine((d) => d.type !== "family_contribution" || d.scope === "personal", "Una aportación familiar se anota en una cuenta personal.");

export const movimientosFin = definirEntidad({
  nombre: "fin_transactions",
  tabla: finTransactions,
  scopeFijo: null,
  actividad: "nunca",
  schema: movimiento,
  aColumnas: (d) => ({
    accountId: d.accountId, type: d.type, amountCents: d.amountCents, adjustmentSign: nulo(d.adjustmentSign), date: d.date, categoryId: nulo(d.categoryId),
    description: vacioANulo(d.description), notes: vacioANulo(d.notes), transferAccountId: nulo(d.transferAccountId),
    recurringRuleId: nulo(d.recurringRuleId), familyContributionId: nulo(d.familyContributionId), isPending: d.isPending,
  }),
  aDatos: (f) => ({
    scope: ambitoDe(f["scope"]), accountId: String(f["accountId"]), type: f["type"] as TipoMov, amountCents: Number(f["amountCents"]),
    adjustmentSign: nulo(f["adjustmentSign"] as "plus" | "minus" | null), date: String(f["date"]), categoryId: nulo(f["categoryId"] as string | null),
    description: nulo(f["description"] as string | null), notes: nulo(f["notes"] as string | null), transferAccountId: nulo(f["transferAccountId"] as string | null),
    recurringRuleId: nulo(f["recurringRuleId"] as string | null), familyContributionId: nulo(f["familyContributionId"] as string | null), isPending: Boolean(f["isPending"]),
  }),
  descripcion: () => "un movimiento",
  async validarRelaciones(tx, v, d) {
    await exigirMismoAmbito(tx, finAccounts, v, d.accountId, d.scope);
    await exigirMismoAmbito(tx, finAccounts, v, d.transferAccountId, d.scope);
    await exigirMismoAmbito(tx, finCategories, v, d.categoryId, d.scope);
  },
});

// ---------------------------------------------------------------------------------------------
// Fase 4B — recurrentes, presupuestos, objetivos y aportaciones a objetivos.
// ---------------------------------------------------------------------------------------------

type TablaFin2 = TablaFin | typeof finRecurringRules | typeof finBudgets | typeof finGoals | typeof finGoalContributions | typeof finValuations | typeof subscriptions | typeof subscriptionPriceHistory;

async function exigirMismoAmbito2(tx: Ejecutor, tabla: TablaFin2, viewer: Viewer, id: string | null | undefined, ambitoPropio: Scope): Promise<void> {
  if (!id) return;
  const [f] = await tx
    .select({ scope: tabla.scope })
    .from(tabla)
    .where(and(eq(tabla.id, id), eq(tabla.familyId, viewer.familyId), or(eq(tabla.scope, "family"), eq(tabla.ownerId, viewer.userId))))
    .limit(1);
  if (!f || f.scope !== ambitoPropio) throw prohibido();
}

const fechaOpc = z.iso.date().nullish();
const importeConSigno = z.number().int().min(-1_000_000_000_000).max(1_000_000_000_000);

export const reglasRecurrentes = definirEntidad({
  nombre: "fin_recurring_rules",
  tabla: finRecurringRules,
  scopeFijo: null,
  actividad: "nunca",
  schema: z
    .object({
      scope: ambito,
      accountId: z.uuid(),
      type: z.enum(["income", "expense", "transfer"]),
      amountCents: importe.refine((n) => n > 0, "El importe debe ser mayor que cero."),
      categoryId: z.uuid().nullish(),
      transferAccountId: z.uuid().nullish(),
      description: opc(160),
      rrule: texto(200),
      nextDate: z.iso.date(),
      autoCreate: z.boolean(),
      endDate: fechaOpc,
    })
    .refine((d) => d.type !== "transfer" || (!!d.transferAccountId && d.transferAccountId !== d.accountId), "Una transferencia recurrente necesita otra cuenta distinta.")
    .refine((d) => d.type === "transfer" || !d.transferAccountId, "Solo las transferencias llevan cuenta de destino.")
    .refine((d) => d.type !== "transfer" || !d.categoryId, "Las transferencias no llevan categoría.")
    .refine((d) => !d.endDate || d.endDate >= d.nextDate, "La fecha final no puede ser anterior a la próxima."),
  aColumnas: (d) => ({
    accountId: d.accountId, type: d.type, amountCents: d.amountCents, categoryId: nulo(d.categoryId), transferAccountId: nulo(d.transferAccountId),
    description: vacioANulo(d.description), rrule: d.rrule, nextDate: d.nextDate, autoCreate: d.autoCreate, endDate: nulo(d.endDate),
  }),
  aDatos: (f) => ({
    scope: ambitoDe(f["scope"]), accountId: String(f["accountId"]), type: f["type"] as "income" | "expense" | "transfer", amountCents: Number(f["amountCents"]),
    categoryId: nulo(f["categoryId"] as string | null), transferAccountId: nulo(f["transferAccountId"] as string | null), description: nulo(f["description"] as string | null),
    rrule: String(f["rrule"]), nextDate: String(f["nextDate"]), autoCreate: Boolean(f["autoCreate"]), endDate: nulo(f["endDate"] as string | null),
  }),
  descripcion: () => "un movimiento recurrente",
  async validarRelaciones(tx, v, d) {
    await exigirMismoAmbito2(tx, finAccounts, v, d.accountId, d.scope);
    await exigirMismoAmbito2(tx, finAccounts, v, d.transferAccountId, d.scope);
    await exigirMismoAmbito2(tx, finCategories, v, d.categoryId, d.scope);
  },
});

export const presupuestos = definirEntidad({
  nombre: "fin_budgets",
  tabla: finBudgets,
  scopeFijo: null,
  actividad: "nunca",
  schema: z.object({
    scope: ambito,
    period: z.enum(["monthly", "yearly"]),
    categoryId: z.uuid(),
    amountCents: importe,
    startsOn: z.iso.date(),
    rollover: z.boolean(),
  }),
  aColumnas: (d) => ({ period: d.period, categoryId: d.categoryId, amountCents: d.amountCents, startsOn: d.startsOn, rollover: d.rollover }),
  aDatos: (f) => ({
    scope: ambitoDe(f["scope"]), period: f["period"] as "monthly" | "yearly", categoryId: String(f["categoryId"]), amountCents: Number(f["amountCents"]),
    startsOn: String(f["startsOn"]), rollover: Boolean(f["rollover"]),
  }),
  descripcion: () => "un presupuesto",
  async validarRelaciones(tx, v, d) {
    await exigirMismoAmbito2(tx, finCategories, v, d.categoryId, d.scope);
  },
});

export const objetivos = definirEntidad({
  nombre: "fin_goals",
  tabla: finGoals,
  scopeFijo: null,
  actividad: "nunca",
  schema: z.object({
    scope: ambito,
    name: texto(80),
    targetCents: importe.refine((n) => n > 0, "La meta debe ser mayor que cero."),
    targetDate: fechaOpc,
    icon: texto(40),
    color: texto(16),
    linkedAccountId: z.uuid().nullish(),
    status: z.enum(["active", "achieved", "archived"]),
    achievedAt: z.iso.datetime().nullish(),
  }),
  aColumnas: (d) => ({
    name: d.name, targetCents: d.targetCents, targetDate: nulo(d.targetDate), icon: d.icon, color: d.color, linkedAccountId: nulo(d.linkedAccountId),
    status: d.status, achievedAt: d.achievedAt ? new Date(d.achievedAt) : null,
  }),
  aDatos: (f) => ({
    scope: ambitoDe(f["scope"]), name: String(f["name"]), targetCents: Number(f["targetCents"]), targetDate: nulo(f["targetDate"] as string | null), icon: String(f["icon"]),
    color: String(f["color"]), linkedAccountId: nulo(f["linkedAccountId"] as string | null), status: f["status"] as "active" | "achieved" | "archived",
    achievedAt: f["achievedAt"] ? (f["achievedAt"] as Date).toISOString() : null,
  }),
  descripcion: (d) => `el objetivo «${d.name}»`,
  async validarRelaciones(tx, v, d) {
    await exigirMismoAmbito2(tx, finAccounts, v, d.linkedAccountId, d.scope);
  },
});

export const aportacionesObjetivo = definirEntidad({
  nombre: "fin_goal_contributions",
  tabla: finGoalContributions,
  scopeFijo: null,
  actividad: "nunca",
  schema: z.object({
    scope: ambito,
    goalId: z.uuid(),
    amountCents: importeConSigno.refine((n) => n !== 0, "La aportación no puede ser cero."),
    date: z.iso.date(),
    transactionId: z.uuid().nullish(),
  }),
  aColumnas: (d) => ({ goalId: d.goalId, amountCents: d.amountCents, date: d.date, transactionId: nulo(d.transactionId) }),
  aDatos: (f) => ({
    scope: ambitoDe(f["scope"]), goalId: String(f["goalId"]), amountCents: Number(f["amountCents"]), date: String(f["date"]), transactionId: nulo(f["transactionId"] as string | null),
  }),
  descripcion: () => "una aportación",
  async validarRelaciones(tx, v, d) {
    await exigirMismoAmbito2(tx, finGoals, v, d.goalId, d.scope);
    await exigirMismoAmbito2(tx, finTransactions, v, d.transactionId, d.scope);
  },
});

// ---------------------------------------------------------------------------------------------
// Fase 4C — valoraciones y suscripciones (personales o familiares).
// ---------------------------------------------------------------------------------------------

export const valoraciones = definirEntidad({
  nombre: "fin_valuations",
  tabla: finValuations,
  scopeFijo: null,
  actividad: "nunca",
  schema: z.object({ scope: ambito, accountId: z.uuid(), date: z.iso.date(), valueCents: importe }),
  aColumnas: (d) => ({ accountId: d.accountId, date: d.date, valueCents: d.valueCents }),
  aDatos: (f) => ({ scope: ambitoDe(f["scope"]), accountId: String(f["accountId"]), date: String(f["date"]), valueCents: Number(f["valueCents"]) }),
  descripcion: () => "una valoración",
  async validarRelaciones(tx, v, d) {
    await exigirMismoAmbito2(tx, finAccounts, v, d.accountId, d.scope);
  },
});

export const suscripciones = definirEntidad({
  nombre: "subscriptions",
  tabla: subscriptions,
  scopeFijo: null,
  actividad: "nunca",
  schema: z.object({
    scope: ambito,
    name: texto(80),
    amountCents: importe,
    billingCycle: z.enum(["weekly", "monthly", "quarterly", "yearly"]),
    nextRenewal: z.iso.date(),
    paymentAccountId: z.uuid().nullish(),
    paymentMethodLabel: opc(80),
    categoryId: z.uuid().nullish(),
    status: z.enum(["active", "trial", "paused", "cancelled"]),
    trialEndsOn: fechaOpc,
    manageUrl: z.url().max(300).nullish(),
    remindDaysBefore: z.number().int().min(0).max(60),
    notes: opc(500),
  }),
  aColumnas: (d) => ({
    name: d.name, amountCents: d.amountCents, billingCycle: d.billingCycle, nextRenewal: d.nextRenewal, paymentAccountId: nulo(d.paymentAccountId),
    paymentMethodLabel: vacioANulo(d.paymentMethodLabel), categoryId: nulo(d.categoryId), status: d.status, trialEndsOn: nulo(d.trialEndsOn),
    manageUrl: nulo(d.manageUrl), remindDaysBefore: d.remindDaysBefore, notes: vacioANulo(d.notes),
  }),
  aDatos: (f) => ({
    scope: ambitoDe(f["scope"]), name: String(f["name"]), amountCents: Number(f["amountCents"]), billingCycle: f["billingCycle"] as "weekly" | "monthly" | "quarterly" | "yearly",
    nextRenewal: String(f["nextRenewal"]), paymentAccountId: nulo(f["paymentAccountId"] as string | null), paymentMethodLabel: nulo(f["paymentMethodLabel"] as string | null),
    categoryId: nulo(f["categoryId"] as string | null), status: f["status"] as "active" | "trial" | "paused" | "cancelled", trialEndsOn: nulo(f["trialEndsOn"] as string | null),
    manageUrl: nulo(f["manageUrl"] as string | null), remindDaysBefore: Number(f["remindDaysBefore"]), notes: nulo(f["notes"] as string | null),
  }),
  descripcion: (d) => `la suscripción «${d.name}»`,
  async validarRelaciones(tx, v, d) {
    await exigirMismoAmbito2(tx, finAccounts, v, d.paymentAccountId, d.scope);
    await exigirMismoAmbito2(tx, finCategories, v, d.categoryId, d.scope);
  },
});

export const historialPrecios = definirEntidad({
  nombre: "subscription_price_history",
  tabla: subscriptionPriceHistory,
  scopeFijo: null,
  actividad: "nunca",
  schema: z.object({ scope: ambito, subscriptionId: z.uuid(), amountCents: importe, effectiveFrom: z.iso.date() }),
  aColumnas: (d) => ({ subscriptionId: d.subscriptionId, amountCents: d.amountCents, effectiveFrom: d.effectiveFrom }),
  aDatos: (f) => ({ scope: ambitoDe(f["scope"]), subscriptionId: String(f["subscriptionId"]), amountCents: Number(f["amountCents"]), effectiveFrom: String(f["effectiveFrom"]) }),
  descripcion: () => "un cambio de precio",
  async validarRelaciones(tx, v, d) {
    await exigirMismoAmbito2(tx, subscriptions, v, d.subscriptionId, d.scope);
  },
});
