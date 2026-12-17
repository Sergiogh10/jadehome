import { and, eq, isNull } from "drizzle-orm";
import { z } from "zod";
import { famContributions, famInsurances, famLiabilitiesMeta, famUtilities, finAccounts } from "../db/schema.js";
import type { Ejecutor, Viewer } from "../db/types.js";
import { prohibido } from "../lib/errors.js";
import { definirEntidad } from "./entidades.js";

// Dinero común (docs/DATA_MODEL.md §4). Todo es SIEMPRE familiar y no lee ni enlaza nada personal.
// No hay actividad (son importes), ni repartos, ni saldo entre los integrantes.

const texto = (max: number) => z.string().trim().min(1).max(max);
const opc = (max: number) => z.string().trim().max(max).nullish();
const vacio = (s: string | null | undefined): string | null => (s && s.length > 0 ? s : null);
const nulo = <T>(v: T | null | undefined): T | null => v ?? null;
const importe = z.number().int().min(0).max(1_000_000_000_000);
const positivo = importe.refine((n) => n > 0, "El importe debe ser mayor que cero.");
const CICLOS = ["monthly", "bimonthly", "quarterly", "yearly"] as const;
type Ciclo = (typeof CICLOS)[number];

/** La cuenta debe existir, ser de la misma familia y ser COMÚN. Una cuenta personal (aunque sea propia) no vale. */
async function exigirCuentaComun(tx: Ejecutor, viewer: Viewer, id: string): Promise<void> {
  const [f] = await tx
    .select({ id: finAccounts.id })
    .from(finAccounts)
    .where(and(eq(finAccounts.id, id), eq(finAccounts.familyId, viewer.familyId), eq(finAccounts.scope, "family"), isNull(finAccounts.deletedAt)))
    .limit(1);
  if (!f) throw prohibido();
}

export const aportacionesComunes = definirEntidad({
  nombre: "fam_contributions",
  tabla: famContributions,
  scopeFijo: "family",
  actividad: "nunca",
  // Cada persona registra las suyas; la otra las ve pero no las toca (docs/PRIVACY.md §2).
  soloDuenoEdita: true,
  schema: z.object({ amountCents: positivo, date: z.iso.date(), toAccountId: z.uuid(), notes: opc(500) }),
  aColumnas: (d) => ({ amountCents: d.amountCents, date: d.date, toAccountId: d.toAccountId, notes: vacio(d.notes) }),
  aDatos: (f) => ({ amountCents: Number(f["amountCents"]), date: String(f["date"]), toAccountId: String(f["toAccountId"]), notes: nulo(f["notes"] as string | null) }),
  descripcion: () => "una aportación",
  async validarRelaciones(tx, v, d) {
    await exigirCuentaComun(tx, v, d.toAccountId);
  },
});

export const deudasComunes = definirEntidad({
  nombre: "fam_liabilities_meta",
  tabla: famLiabilitiesMeta,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({
    accountId: z.uuid(),
    principalCents: positivo,
    interestRateBp: z.number().int().min(0).max(10_000),
    termMonths: z.number().int().min(1).max(720),
    startDate: z.iso.date(),
    monthlyPaymentCents: importe,
    lender: opc(80),
  }),
  aColumnas: (d) => ({
    accountId: d.accountId, principalCents: d.principalCents, interestRateBp: d.interestRateBp, termMonths: d.termMonths,
    startDate: d.startDate, monthlyPaymentCents: d.monthlyPaymentCents, lender: vacio(d.lender),
  }),
  aDatos: (f) => ({
    accountId: String(f["accountId"]), principalCents: Number(f["principalCents"]), interestRateBp: Number(f["interestRateBp"]), termMonths: Number(f["termMonths"]),
    startDate: String(f["startDate"]), monthlyPaymentCents: Number(f["monthlyPaymentCents"]), lender: nulo(f["lender"] as string | null),
  }),
  descripcion: () => "un préstamo",
  async validarRelaciones(tx, v, d) {
    await exigirCuentaComun(tx, v, d.accountId);
  },
});

export const seguros = definirEntidad({
  nombre: "fam_insurances",
  tabla: famInsurances,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({
    type: z.enum(["home", "life", "car", "health", "pet", "travel", "other"]),
    provider: texto(80),
    premiumCents: importe,
    billingCycle: z.enum(CICLOS),
    renewalDate: z.iso.date().nullish(),
    coverageNotes: opc(1000),
  }),
  aColumnas: (d) => ({ type: d.type, provider: d.provider, premiumCents: d.premiumCents, billingCycle: d.billingCycle, renewalDate: nulo(d.renewalDate), coverageNotes: vacio(d.coverageNotes) }),
  aDatos: (f) => ({
    type: f["type"] as "home" | "life" | "car" | "health" | "pet" | "travel" | "other", provider: String(f["provider"]), premiumCents: Number(f["premiumCents"]),
    billingCycle: f["billingCycle"] as Ciclo, renewalDate: nulo(f["renewalDate"] as string | null), coverageNotes: nulo(f["coverageNotes"] as string | null),
  }),
  descripcion: () => "un seguro",
});

export const suministros = definirEntidad({
  nombre: "fam_utilities",
  tabla: famUtilities,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({
    type: z.enum(["electricity", "water", "gas", "internet", "phone", "community", "other"]),
    provider: texto(80),
    avgAmountCents: importe,
    billingCycle: z.enum(CICLOS),
  }),
  aColumnas: (d) => ({ type: d.type, provider: d.provider, avgAmountCents: d.avgAmountCents, billingCycle: d.billingCycle }),
  aDatos: (f) => ({
    type: f["type"] as "electricity" | "water" | "gas" | "internet" | "phone" | "community" | "other", provider: String(f["provider"]),
    avgAmountCents: Number(f["avgAmountCents"]), billingCycle: f["billingCycle"] as Ciclo,
  }),
  descripcion: () => "un suministro",
});
