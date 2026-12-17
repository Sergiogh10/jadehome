import { and, eq } from "drizzle-orm";
import { z } from "zod";
import { achievementUnlocks, bookings, countryVisits, dreamDestinationPrefs, dreamDestinations, entityLinks, finTransactions, itineraryItems, packingItems, patches, tripExperiences, trips } from "../db/schema.js";
import type { Ejecutor, Viewer } from "../db/types.js";
import { cifrar, descifrar } from "../lib/cifrado.js";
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

// Viajes. Sus partes (itinerario, reservas, equipaje…) deben colgar de un viaje de la familia.

const texto = (max: number) => z.string().trim().min(1).max(max);
const importe = z.number().int().min(0).max(1_000_000_000_000).nullish();
const numeroONulo = (v: unknown): number | null => (v === null || v === undefined ? null : Number(v));
const texOpc = (f: Record<string, unknown>, k: string) => nulo(f[k] as string | null);
const momento = z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/).nullish();

/** El viaje puede estar recién borrado por la otra persona: basta con que sea de la familia. */
async function exigirViaje(tx: Ejecutor, viewer: Viewer, id: string): Promise<void> {
  const [x] = await tx.select({ id: trips.id }).from(trips).where(and(eq(trips.id, id), eq(trips.familyId, viewer.familyId))).limit(1);
  if (!x) throw prohibido();
}

export const viajes = definirEntidad({
  nombre: "trips",
  tabla: trips,
  scopeFijo: "family",
  actividad: "solo-alta",
  schema: z.object({
    title: texto(120),
    status: z.enum(["idea", "planning", "booked", "ongoing", "done"]),
    startDate: fecha,
    endDate: fecha,
    budgetCents: importe,
    participantIds: z.array(z.uuid()).min(1).max(2),
    countryCodes: z.array(pais).max(20),
    notes: opc(1000),
  }),
  aColumnas: (d) => ({
    title: d.title, status: d.status, startDate: nulo(d.startDate), endDate: nulo(d.endDate), budgetCents: nulo(d.budgetCents),
    participantIds: d.participantIds, countryCodes: d.countryCodes, notes: vacio(d.notes),
  }),
  aDatos: (f) => ({
    title: String(f["title"]), status: f["status"] as "idea" | "planning" | "booked" | "ongoing" | "done", startDate: texOpc(f, "startDate"),
    endDate: texOpc(f, "endDate"), budgetCents: numeroONulo(f["budgetCents"]), participantIds: (f["participantIds"] ?? []) as string[],
    countryCodes: (f["countryCodes"] ?? []) as string[], notes: texOpc(f, "notes"),
  }),
  descripcion: (d) => `el viaje «${d.title}»`,
  validarRelaciones: (tx, v, d) => exigirMiembros(tx, v, d.participantIds),
});

export const itinerario = definirEntidad({
  nombre: "itinerary_items",
  tabla: itineraryItems,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({
    tripId: z.uuid(), date: z.iso.date(), time: z.string().regex(/^\d{2}:\d{2}$/).nullish(), title: texto(120),
    kind: z.enum(["activity", "transfer", "meal", "free"]), locationName: opc(120), notes: opc(500), position: z.number().int().min(0).max(1000),
  }),
  aColumnas: (d) => ({ tripId: d.tripId, date: d.date, time: nulo(d.time), title: d.title, kind: d.kind, locationName: vacio(d.locationName), notes: vacio(d.notes), position: d.position }),
  aDatos: (f) => ({
    tripId: String(f["tripId"]), date: String(f["date"]), time: texOpc(f, "time"), title: String(f["title"]),
    kind: f["kind"] as "activity" | "transfer" | "meal" | "free", locationName: texOpc(f, "locationName"), notes: texOpc(f, "notes"), position: Number(f["position"]),
  }),
  descripcion: () => "una parada",
  validarRelaciones: (tx, v, d) => exigirViaje(tx, v, d.tripId),
});

export const reservasViaje = definirEntidad({
  nombre: "bookings",
  tabla: bookings,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({
    tripId: z.uuid(), type: z.enum(["flight", "hotel", "car", "train", "ferry", "activity", "insurance", "transfer"]), provider: texto(120),
    locator: opc(60), startsAt: momento, endsAt: momento, fromPlace: opc(80), toPlace: opc(80), costCents: importe,
    paid: z.boolean(), confirmed: z.boolean(), notes: opc(500),
  }),
  aColumnas: (d) => ({
    tripId: d.tripId, type: d.type, provider: d.provider, locatorEnc: d.locator ? cifrar(d.locator) : null, startsAt: nulo(d.startsAt), endsAt: nulo(d.endsAt),
    fromPlace: vacio(d.fromPlace), toPlace: vacio(d.toPlace), costCents: nulo(d.costCents), paid: d.paid, confirmed: d.confirmed, notes: vacio(d.notes),
  }),
  aDatos: (f) => ({
    tripId: String(f["tripId"]), type: f["type"] as "flight" | "hotel" | "car" | "train" | "ferry" | "activity" | "insurance" | "transfer",
    provider: String(f["provider"]), locator: descifrar(f["locatorEnc"] as Buffer | null), startsAt: texOpc(f, "startsAt"), endsAt: texOpc(f, "endsAt"),
    fromPlace: texOpc(f, "fromPlace"), toPlace: texOpc(f, "toPlace"), costCents: numeroONulo(f["costCents"]), paid: Boolean(f["paid"]),
    confirmed: Boolean(f["confirmed"]), notes: texOpc(f, "notes"),
  }),
  descripcion: () => "una reserva",
  validarRelaciones: (tx, v, d) => exigirViaje(tx, v, d.tripId),
});

export const equipaje = definirEntidad({
  nombre: "packing_items",
  tabla: packingItems,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({ tripId: z.uuid(), name: texto(120), assigneeId: z.uuid().nullish(), packed: z.boolean() }),
  aColumnas: (d) => ({ tripId: d.tripId, name: d.name, assigneeId: nulo(d.assigneeId), packed: d.packed }),
  aDatos: (f) => ({ tripId: String(f["tripId"]), name: String(f["name"]), assigneeId: texOpc(f, "assigneeId"), packed: Boolean(f["packed"]) }),
  descripcion: () => "algo del equipaje",
  async validarRelaciones(tx, v, d) {
    await exigirViaje(tx, v, d.tripId);
    await exigirMiembro(tx, v, d.assigneeId);
  },
});

export const experiencias = definirEntidad({
  nombre: "trip_experiences",
  tabla: tripExperiences,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({ tripId: z.uuid(), title: texto(120), achievementKey: z.string().regex(/^[a-z0-9_]{1,60}$/).nullish(), done: z.boolean() }),
  aColumnas: (d) => ({ tripId: d.tripId, title: d.title, achievementKey: nulo(d.achievementKey), done: d.done }),
  aDatos: (f) => ({ tripId: String(f["tripId"]), title: String(f["title"]), achievementKey: texOpc(f, "achievementKey"), done: Boolean(f["done"]) }),
  descripcion: () => "una experiencia",
  validarRelaciones: (tx, v, d) => exigirViaje(tx, v, d.tripId),
});

export const enlaces = definirEntidad({
  nombre: "entity_links",
  tabla: entityLinks,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({ fromEntity: z.literal("fin_transactions"), fromId: z.uuid(), toEntity: z.literal("trips"), toId: z.uuid(), relation: z.literal("expense_of") }),
  aColumnas: (d) => ({ fromEntity: d.fromEntity, fromId: d.fromId, toEntity: d.toEntity, toId: d.toId, relation: d.relation }),
  aDatos: (f) => ({ fromEntity: "fin_transactions" as const, fromId: String(f["fromId"]), toEntity: "trips" as const, toId: String(f["toId"]), relation: "expense_of" as const }),
  descripcion: () => "un gasto enlazado",
  async validarRelaciones(tx, v, d) {
    await exigirViaje(tx, v, d.toId);
    // Un enlace familiar nunca puede apuntar a un movimiento personal (ni siquiera propio).
    const [m] = await tx
      .select({ id: finTransactions.id })
      .from(finTransactions)
      .where(and(eq(finTransactions.id, d.fromId), eq(finTransactions.familyId, v.familyId), eq(finTransactions.scope, "family")))
      .limit(1);
    if (!m) throw prohibido();
  },
});
