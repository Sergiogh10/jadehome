import { and, eq } from "drizzle-orm";
import { z } from "zod";
import { achievementUnlocks, countryVisits, dreamDestinationPrefs, dreamDestinations, patches } from "../db/schema.js";
import type { Ejecutor, Viewer } from "../db/types.js";
import { prohibido } from "../lib/errors.js";
import { exigirMiembro } from "./compra.js";
import { definirEntidad } from "./entidades.js";

// Pasaporte (docs/DATA_MODEL.md §8). Todo es familiar; solo la preferencia sobre un destino soñado es de cada persona.
// El estado digital de un parche no se guarda: la app lo calcula.

/** ISO 3166-1 alfa-2. Escocia tiene parche propio en el lienzo y no tiene código de país: `GB-SCT`. */
const pais = z.string().regex(/^([A-Z]{2}|GB-SCT)$/);
const fecha = z.iso.date().nullish();
const opc = (max: number) => z.string().trim().max(max).nullish();
const vacio = (s: string | null | undefined): string | null => (s && s.length > 0 ? s : null);
const nulo = <T>(v: T | null | undefined): T | null => v ?? null;

const nombres = new Intl.DisplayNames(["es-ES"], { type: "region" });
const nombrePais = (codigo: string): string => (codigo === "GB-SCT" ? "Escocia" : (nombres.of(codigo) ?? codigo));

async function exigirMiembros(tx: Ejecutor, viewer: Viewer, ids: string[]): Promise<void> {
  for (const id of ids) await exigirMiembro(tx, viewer, id);
}

export const visitas = definirEntidad({
  nombre: "country_visits",
  tabla: countryVisits,
  scopeFijo: "family",
  actividad: "solo-alta",
  schema: z.object({
    countryCode: pais,
    userIds: z.array(z.uuid()).min(1).max(2),
    firstVisitOn: fecha,
    source: z.enum(["trip", "manual"]),
  }),
  aColumnas: (d) => ({ countryCode: d.countryCode, userIds: d.userIds, firstVisitOn: nulo(d.firstVisitOn), source: d.source }),
  aDatos: (f) => ({
    countryCode: String(f["countryCode"]), userIds: (f["userIds"] ?? []) as string[], firstVisitOn: nulo(f["firstVisitOn"] as string | null),
    source: f["source"] as "trip" | "manual",
  }),
  descripcion: (d) => `la visita a ${nombrePais(d.countryCode)}`,
  validarRelaciones: (tx, v, d) => exigirMiembros(tx, v, d.userIds),
});

export const parches = definirEntidad({
  nombre: "patches",
  tabla: patches,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({ countryCode: pais, physicalStatus: z.enum(["have", "pending"]), obtainedOn: fecha, notes: opc(500) }),
  aColumnas: (d) => ({ countryCode: d.countryCode, physicalStatus: d.physicalStatus, obtainedOn: nulo(d.obtainedOn), notes: vacio(d.notes) }),
  aDatos: (f) => ({
    countryCode: String(f["countryCode"]), physicalStatus: f["physicalStatus"] as "have" | "pending",
    obtainedOn: nulo(f["obtainedOn"] as string | null), notes: nulo(f["notes"] as string | null),
  }),
  descripcion: (d) => `el parche de ${nombrePais(d.countryCode)}`,
});

export const logros = definirEntidad({
  nombre: "achievement_unlocks",
  tabla: achievementUnlocks,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({ achievementKey: z.string().regex(/^[a-z0-9_]{1,60}$/), unlockedOn: z.iso.date(), confirmedBy: z.array(z.uuid()).min(1).max(2) }),
  aColumnas: (d) => ({ achievementKey: d.achievementKey, unlockedOn: d.unlockedOn, confirmedBy: d.confirmedBy }),
  aDatos: (f) => ({ achievementKey: String(f["achievementKey"]), unlockedOn: String(f["unlockedOn"]), confirmedBy: (f["confirmedBy"] ?? []) as string[] }),
  descripcion: () => "un logro",
  validarRelaciones: (tx, v, d) => exigirMiembros(tx, v, d.confirmedBy),
});

const ESTACIONES = ["spring", "summer", "autumn", "winter"] as const;

export const destinos = definirEntidad({
  nombre: "dream_destinations",
  tabla: dreamDestinations,
  scopeFijo: "family",
  actividad: "solo-alta",
  schema: z.object({
    countryCode: pais,
    region: opc(120),
    priority: z.enum(["low", "medium", "high"]),
    seasons: z.array(z.enum(ESTACIONES)).max(4),
    budgetCents: z.number().int().min(0).max(1_000_000_000_000).nullish(),
    notes: opc(1000),
  }),
  aColumnas: (d) => ({ countryCode: d.countryCode, region: vacio(d.region), priority: d.priority, seasons: d.seasons, budgetCents: nulo(d.budgetCents), notes: vacio(d.notes) }),
  aDatos: (f) => ({
    countryCode: String(f["countryCode"]), region: nulo(f["region"] as string | null), priority: f["priority"] as "low" | "medium" | "high",
    seasons: (f["seasons"] ?? []) as Array<(typeof ESTACIONES)[number]>, budgetCents: f["budgetCents"] === null || f["budgetCents"] === undefined ? null : Number(f["budgetCents"]),
    notes: nulo(f["notes"] as string | null),
  }),
  descripcion: (d) => `el destino soñado ${nombrePais(d.countryCode)}`,
});

export const preferenciasDestino = definirEntidad({
  nombre: "dream_destination_prefs",
  tabla: dreamDestinationPrefs,
  scopeFijo: "family",
  actividad: "nunca",
  soloDuenoEdita: true,
  schema: z.object({ destinationId: z.uuid(), interest: z.enum(["love", "like", "maybe"]) }),
  aColumnas: (d) => ({ destinationId: d.destinationId, interest: d.interest }),
  aDatos: (f) => ({ destinationId: String(f["destinationId"]), interest: f["interest"] as "love" | "like" | "maybe" }),
  descripcion: () => "una preferencia",
  async validarRelaciones(tx, v, d) {
    // El destino puede estar recién borrado por la otra persona: basta con que sea de la familia.
    const [x] = await tx.select({ id: dreamDestinations.id }).from(dreamDestinations).where(and(eq(dreamDestinations.id, d.destinationId), eq(dreamDestinations.familyId, v.familyId))).limit(1);
    if (!x) throw prohibido();
  },
});
