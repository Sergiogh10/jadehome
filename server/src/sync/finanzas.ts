import { and, eq, or } from "drizzle-orm";
import { z } from "zod";
import { finAccounts, finCategories, finTransactions } from "../db/schema.js";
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
