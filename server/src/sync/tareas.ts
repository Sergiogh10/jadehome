import { and, eq, isNull, or } from "drizzle-orm";
import { z } from "zod";
import type { Ejecutor, Viewer } from "../db/types.js";
import { rooms, taskCompletions, taskLists, tasks } from "../db/schema.js";
import { prohibido } from "../lib/errors.js";
import * as auth from "../repos/auth-repo.js";
import { exigirEnFamilia } from "./compra.js";
import { definirEntidad } from "./entidades.js";
import type { Scope } from "./entidades.js";

// Casa y tareas (docs/DATA_MODEL.md §7). Las tareas y sus listas admiten los dos ámbitos.

const texto = (max: number) => z.string().trim().min(1).max(max);
const nulo = <T>(v: T | null | undefined): T | null => v ?? null;
const ambito = z.enum(["personal", "family"]);

/** Un registro enlazado debe ser de la familia y visible para quien escribe: nunca el personal de otra persona. */
async function exigirVisible(tx: Ejecutor, tabla: typeof tasks | typeof taskLists, viewer: Viewer, id: string | null | undefined): Promise<Scope | null> {
  if (!id) return null;
  const [f] = await tx
    .select({ scope: tabla.scope })
    .from(tabla)
    .where(and(eq(tabla.id, id), eq(tabla.familyId, viewer.familyId), isNull(tabla.deletedAt), or(eq(tabla.scope, "family"), eq(tabla.ownerId, viewer.userId))))
    .limit(1);
  if (!f) throw prohibido(); // no se distingue «no existe» de «es de otra persona»
  return f.scope;
}

async function exigirMiembros(tx: Ejecutor, viewer: Viewer, ids: Array<string | null | undefined>): Promise<void> {
  const quienes = ids.filter((x): x is string => !!x);
  if (quienes.length === 0) return;
  const miembros = new Set((await auth.miembrosDeFamilia(tx, viewer.familyId)).map((m) => m.userId));
  if (quienes.some((q) => !miembros.has(q))) throw prohibido();
}

export const estancias = definirEntidad({
  nombre: "rooms",
  tabla: rooms,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({
    name: texto(60),
    type: z.enum(["living", "kitchen", "bedroom", "bathroom", "terrace", "office", "garage", "storage", "general", "custom"]),
  }),
  aColumnas: (d) => ({ name: d.name, type: d.type }),
  aDatos: (f) => ({ name: String(f["name"]), type: f["type"] as "living" | "kitchen" | "bedroom" | "bathroom" | "terrace" | "office" | "garage" | "storage" | "general" | "custom" }),
  descripcion: (d) => `la estancia «${d.name}»`,
});

export const listasTareas = definirEntidad({
  nombre: "task_lists",
  tabla: taskLists,
  scopeFijo: null,
  actividad: "nunca",
  schema: z.object({ name: texto(80), icon: texto(40), scope: ambito }),
  aColumnas: (d) => ({ name: d.name, icon: d.icon }),
  aDatos: (f) => ({ name: String(f["name"]), icon: String(f["icon"]), scope: f["scope"] === "family" ? ("family" as const) : ("personal" as const) }),
  descripcion: (d) => `la lista de tareas «${d.name}»`,
});

const tarea = z
  .object({
    scope: ambito,
    listId: z.uuid().nullish(),
    parentId: z.uuid().nullish(),
    title: texto(160),
    notes: z.string().trim().max(1000).nullish(),
    assignment: z.enum(["unassigned", "assigned", "shared", "rotating"]),
    assigneeId: z.uuid().nullish(),
    rotation: z.array(z.uuid()).max(2).nullish(),
    priority: z.enum(["none", "low", "medium", "high"]),
    dueDate: z.iso.date().nullish(),
    dueTime: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/).nullish(),
    rrule: z.string().trim().max(200).nullish(),
    roomId: z.uuid().nullish(),
    completedAt: z.iso.datetime().nullish(),
    completedBy: z.uuid().nullish(),
  })
  .refine((d) => d.assignment !== "assigned" || !!d.assigneeId, "Una tarea asignada necesita responsable.")
  .refine((d) => d.assignment !== "rotating" || (d.rotation?.length ?? 0) >= 2, "Un turno alterno necesita dos personas.")
  .refine((d) => d.scope === "family" || d.assignment === "unassigned", "Una tarea personal no se asigna a nadie.");

export const tareas = definirEntidad({
  nombre: "tasks",
  tabla: tasks,
  scopeFijo: null,
  actividad: "solo-alta", // completar y reprogramar a diario no debe llenar el centro de actividad
  schema: tarea,
  aColumnas: (d) => ({
    listId: nulo(d.listId), parentId: nulo(d.parentId), title: d.title, notes: d.notes && d.notes.length > 0 ? d.notes : null,
    assignment: d.assignment, assigneeId: nulo(d.assigneeId), rotation: nulo(d.rotation), priority: d.priority, dueDate: nulo(d.dueDate),
    dueTime: nulo(d.dueTime), rrule: d.rrule && d.rrule.length > 0 ? d.rrule : null, roomId: nulo(d.roomId),
    completedAt: d.completedAt ? new Date(d.completedAt) : null, completedBy: nulo(d.completedBy),
  }),
  aDatos: (f) => ({
    scope: f["scope"] === "family" ? ("family" as const) : ("personal" as const), listId: nulo(f["listId"] as string | null),
    parentId: nulo(f["parentId"] as string | null), title: String(f["title"]), notes: nulo(f["notes"] as string | null),
    assignment: f["assignment"] as "unassigned" | "assigned" | "shared" | "rotating", assigneeId: nulo(f["assigneeId"] as string | null),
    rotation: nulo(f["rotation"] as string[] | null), priority: f["priority"] as "none" | "low" | "medium" | "high",
    dueDate: nulo(f["dueDate"] as string | null), dueTime: nulo(f["dueTime"] as string | null), rrule: nulo(f["rrule"] as string | null),
    roomId: nulo(f["roomId"] as string | null), completedAt: f["completedAt"] ? (f["completedAt"] as Date).toISOString() : null,
    completedBy: nulo(f["completedBy"] as string | null),
  }),
  descripcion: (d) => `la tarea «${d.title}»`,
  async validarRelaciones(tx, v, d) {
    // Una tarea familiar no puede colgar de algo personal: quien no es dueño de eso no podría verla completa.
    const lista = await exigirVisible(tx, taskLists, v, d.listId);
    const padre = await exigirVisible(tx, tasks, v, d.parentId);
    if (d.scope === "family" && (lista === "personal" || padre === "personal")) throw prohibido();
    await exigirEnFamilia(tx, rooms, v, d.roomId);
    await exigirMiembros(tx, v, [d.assigneeId, d.completedBy, ...(d.rotation ?? [])]);
  },
});

export const finalizaciones = definirEntidad({
  nombre: "task_completions",
  tabla: taskCompletions,
  scopeFijo: null,
  actividad: "siempre",
  verboAlta: "ha completado",
  schema: z.object({ scope: ambito, taskId: z.uuid(), taskTitle: texto(160), completedBy: z.uuid(), completedAt: z.iso.datetime() }),
  aColumnas: (d) => ({ taskId: d.taskId, taskTitle: d.taskTitle, completedBy: d.completedBy, completedAt: new Date(d.completedAt) }),
  aDatos: (f) => ({
    scope: f["scope"] === "family" ? ("family" as const) : ("personal" as const), taskId: String(f["taskId"]), taskTitle: String(f["taskTitle"]),
    completedBy: String(f["completedBy"]), completedAt: (f["completedAt"] as Date).toISOString(),
  }),
  descripcion: (d) => `la tarea «${d.taskTitle}»`,
  async validarRelaciones(tx, v, d) {
    // El historial hereda el ámbito de su tarea: lo hecho en una tarea personal no puede quedar a la vista de la familia.
    const ambitoTarea = await exigirVisible(tx, tasks, v, d.taskId);
    if (ambitoTarea !== d.scope) throw prohibido();
    await exigirMiembros(tx, v, [d.completedBy]);
  },
});
