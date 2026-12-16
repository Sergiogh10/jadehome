import { z } from "zod";
import { petEvents, petSchedules, pets } from "../db/schema.js";
import { exigirEnFamilia } from "./compra.js";
import { definirEntidad } from "./entidades.js";
import { prohibido } from "../lib/errors.js";
import * as auth from "../repos/auth-repo.js";

// Jade (docs/DATA_MODEL.md §8): todo es familiar, así que cualquiera de los dos lo ve y lo edita.

const texto = (max: number) => z.string().trim().min(1).max(max);
const opc = (max: number) => z.string().trim().max(max).nullish();
const vacioANulo = (s: string | null | undefined): string | null => (s && s.length > 0 ? s : null);
const nulo = <T>(v: T | null | undefined): T | null => v ?? null;
const hora = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);

const TIPOS = ["fed", "medication", "care", "vaccine", "deworming", "vet_visit", "weight", "note"] as const;
type Tipo = (typeof TIPOS)[number];
const tipo = z.enum(TIPOS);

/** Cómo se nombra cada tipo en el centro de actividad («Sergio ha anotado la comida»). */
const NOMBRE: Record<Tipo, string> = {
  fed: "la comida", medication: "la medicación", care: "un cuidado", vaccine: "una vacuna",
  deworming: "una desparasitación", vet_visit: "una visita al veterinario", weight: "el peso", note: "una nota",
};

export const mascotas = definirEntidad({
  nombre: "pets",
  tabla: pets,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({
    name: texto(60), species: z.enum(["cat", "dog", "other"]), breed: opc(80), sex: z.enum(["female", "male", "unknown"]),
    birthDate: z.iso.date().nullish(), foodNotes: opc(500), notes: opc(1000),
  }),
  aColumnas: (d) => ({ name: d.name, species: d.species, breed: vacioANulo(d.breed), sex: d.sex, birthDate: nulo(d.birthDate), foodNotes: vacioANulo(d.foodNotes), notes: vacioANulo(d.notes) }),
  aDatos: (f) => ({
    name: String(f["name"]), species: f["species"] as "cat" | "dog" | "other", breed: nulo(f["breed"] as string | null),
    sex: f["sex"] as "female" | "male" | "unknown", birthDate: nulo(f["birthDate"] as string | null),
    foodNotes: nulo(f["foodNotes"] as string | null), notes: nulo(f["notes"] as string | null),
  }),
  descripcion: (d) => `la ficha de ${d.name}`,
});

export const eventosMascota = definirEntidad({
  nombre: "pet_events",
  tabla: petEvents,
  scopeFijo: "family",
  actividad: "solo-alta", // corregir una nota no debe repetirse en la actividad
  verboAlta: "ha anotado",
  schema: z
    .object({
      petId: z.uuid(), type: tipo, occurredAt: z.iso.datetime(), performedBy: z.uuid(),
      value: z.number().positive().max(999).nullish(), details: opc(500), nextDueOn: z.iso.date().nullish(),
    })
    .refine((d) => d.type !== "weight" || d.value != null, "El peso necesita un valor en kg."),
  aColumnas: (d) => ({
    petId: d.petId, type: d.type, occurredAt: new Date(d.occurredAt), performedBy: d.performedBy,
    value: d.type === "weight" ? nulo(d.value) : null, details: vacioANulo(d.details), nextDueOn: nulo(d.nextDueOn),
  }),
  aDatos: (f) => ({
    petId: String(f["petId"]), type: f["type"] as Tipo, occurredAt: (f["occurredAt"] as Date).toISOString(), performedBy: String(f["performedBy"]),
    value: nulo(f["value"] as number | null), details: nulo(f["details"] as string | null), nextDueOn: nulo(f["nextDueOn"] as string | null),
  }),
  descripcion: (d) => NOMBRE[d.type],
  async validarRelaciones(tx, v, d) {
    await exigirEnFamilia(tx, pets, v, d.petId);
    // «Quién lo hizo» debe ser de la familia: es lo que se enseña en la pantalla de Jade.
    const miembros = await auth.miembrosDeFamilia(tx, v.familyId);
    if (!miembros.some((m) => m.userId === d.performedBy)) throw prohibido();
  },
});

export const rutinasMascota = definirEntidad({
  nombre: "pet_schedules",
  tabla: petSchedules,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({ petId: z.uuid(), type: tipo, name: texto(80), rrule: texto(200), timeOfDay: hora.nullish(), dose: opc(80), active: z.boolean() }),
  aColumnas: (d) => ({ petId: d.petId, type: d.type, name: d.name, rrule: d.rrule, timeOfDay: nulo(d.timeOfDay), dose: vacioANulo(d.dose), active: d.active }),
  aDatos: (f) => ({
    petId: String(f["petId"]), type: f["type"] as Tipo, name: String(f["name"]), rrule: String(f["rrule"]),
    timeOfDay: nulo(f["timeOfDay"] as string | null), dose: nulo(f["dose"] as string | null), active: Boolean(f["active"]),
  }),
  descripcion: (d) => `la rutina «${d.name}»`,
  validarRelaciones: (tx, v, d) => exigirEnFamilia(tx, pets, v, d.petId),
});
