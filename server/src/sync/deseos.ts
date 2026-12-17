import { and, eq, isNull } from "drizzle-orm";
import { z } from "zod";
import { attachments, giftReservations, planCollectionItems, planCollections, planFavorites, plans, wishImages, wishes } from "../db/schema.js";
import type { Ejecutor, Viewer } from "../db/types.js";
import { prohibido } from "../lib/errors.js";
import { exigirEnFamilia } from "./compra.js";
import { definirEntidad } from "./entidades.js";

// Deseos, regalos secretos y planes (docs/DATA_MODEL.md §5, docs/PRIVACY.md §4).
// La reserva de un regalo es SIEMPRE personal de quien regala: nunca deja actividad y nunca toca el deseo.

const texto = (max: number) => z.string().trim().min(1).max(max);
const opc = (max: number) => z.string().trim().max(max).nullish();
const vacio = (s: string | null | undefined): string | null => (s && s.length > 0 ? s : null);
const nulo = <T>(v: T | null | undefined): T | null => v ?? null;
const importe = z.number().int().min(0).max(1_000_000_000_000).nullish();
/** Solo enlaces web: la app los abre tal cual. */
const enlace = z.url({ protocol: /^https?$/ }).max(500).nullish();
const fecha = z.iso.date().nullish();
const numeroONulo = (v: unknown): number | null => (v === null || v === undefined ? null : Number(v));

export const deseos = definirEntidad({
  nombre: "wishes",
  tabla: wishes,
  scopeFijo: "family",
  actividad: "solo-alta",
  // Solo la persona dueña del deseo lo edita o borra; la otra solo lo ve.
  soloDuenoEdita: true,
  schema: z.object({
    type: z.enum(["product", "experience"]),
    name: texto(120),
    url: enlace,
    approxPriceCents: importe,
    size: opc(40),
    color: opc(40),
    variant: opc(80),
    category: opc(40),
    priority: z.enum(["low", "medium", "high"]),
    description: opc(1000),
    addedOn: z.iso.date(),
    obtained: z.boolean(),
  }),
  aColumnas: (d) => ({
    type: d.type, name: d.name, url: nulo(d.url), approxPriceCents: nulo(d.approxPriceCents), size: vacio(d.size), color: vacio(d.color), variant: vacio(d.variant),
    category: vacio(d.category), priority: d.priority, description: vacio(d.description), addedOn: d.addedOn, obtained: d.obtained,
  }),
  aDatos: (f) => ({
    type: f["type"] as "product" | "experience", name: String(f["name"]), url: nulo(f["url"] as string | null), approxPriceCents: numeroONulo(f["approxPriceCents"]),
    size: nulo(f["size"] as string | null), color: nulo(f["color"] as string | null), variant: nulo(f["variant"] as string | null), category: nulo(f["category"] as string | null),
    priority: f["priority"] as "low" | "medium" | "high", description: nulo(f["description"] as string | null), addedOn: String(f["addedOn"]), obtained: Boolean(f["obtained"]),
  }),
  descripcion: (d) => `el deseo «${d.name}»`,
});

/** El deseo debe ser de la familia y de la OTRA persona. Puede estar borrado: la reserva se conserva y se puede seguir editando. */
async function exigirDeseoAjeno(tx: Ejecutor, viewer: Viewer, id: string): Promise<void> {
  const [f] = await tx.select({ ownerId: wishes.ownerId }).from(wishes).where(and(eq(wishes.id, id), eq(wishes.familyId, viewer.familyId))).limit(1);
  if (!f || f.ownerId === viewer.userId) throw prohibido();
}

export const reservas = definirEntidad({
  nombre: "gift_reservations",
  tabla: giftReservations,
  scopeFijo: "personal",
  actividad: "nunca",
  schema: z.object({
    wishId: z.uuid(),
    status: z.enum(["reserved", "bought", "wrapped", "delivered"]),
    realPriceCents: importe,
    boughtOn: fecha,
    deliverOn: fecha,
    privateNotes: opc(1000),
    occasion: z.enum(["birthday", "anniversary", "christmas", "just_because", "other"]),
  }),
  aColumnas: (d) => ({
    wishId: d.wishId, status: d.status, realPriceCents: nulo(d.realPriceCents), boughtOn: nulo(d.boughtOn), deliverOn: nulo(d.deliverOn),
    privateNotes: vacio(d.privateNotes), occasion: d.occasion,
  }),
  aDatos: (f) => ({
    wishId: String(f["wishId"]), status: f["status"] as "reserved" | "bought" | "wrapped" | "delivered", realPriceCents: numeroONulo(f["realPriceCents"]),
    boughtOn: nulo(f["boughtOn"] as string | null), deliverOn: nulo(f["deliverOn"] as string | null), privateNotes: nulo(f["privateNotes"] as string | null),
    occasion: f["occasion"] as "birthday" | "anniversary" | "christmas" | "just_because" | "other",
  }),
  descripcion: () => "un regalo",
  async validarRelaciones(tx, v, d) {
    await exigirDeseoAjeno(tx, v, d.wishId);
  },
});

export const fotosDeseo = definirEntidad({
  nombre: "wish_images",
  tabla: wishImages,
  scopeFijo: "family",
  actividad: "nunca",
  soloDuenoEdita: true,
  schema: z.object({ wishId: z.uuid(), attachmentId: z.uuid(), position: z.number().int().min(0).max(20) }),
  aColumnas: (d) => ({ wishId: d.wishId, attachmentId: d.attachmentId, position: d.position }),
  aDatos: (f) => ({ wishId: String(f["wishId"]), attachmentId: String(f["attachmentId"]), position: Number(f["position"]) }),
  descripcion: () => "una foto",
  async validarRelaciones(tx, v, d) {
    // Solo se ponen fotos en deseos propios, y solo fotos subidas por una misma (o aún sin subir).
    const [w] = await tx.select({ ownerId: wishes.ownerId }).from(wishes).where(and(eq(wishes.id, d.wishId), eq(wishes.familyId, v.familyId))).limit(1);
    if (!w || w.ownerId !== v.userId) throw prohibido();
    const [a] = await tx.select({ ownerId: attachments.ownerId, familyId: attachments.familyId }).from(attachments).where(eq(attachments.id, d.attachmentId)).limit(1);
    if (a && (a.familyId !== v.familyId || a.ownerId !== v.userId)) throw prohibido();
  },
});

const CATEGORIAS = ["restaurants", "food", "cinema", "series", "culture", "nature", "adventure", "sport", "diving", "getaway", "wellness", "experience", "at_home"] as const;
const ESTACIONES = ["spring", "summer", "autumn", "winter"] as const;

export const planes = definirEntidad({
  nombre: "plans",
  tabla: plans,
  scopeFijo: "family",
  actividad: "solo-alta",
  schema: z.object({
    title: texto(120),
    category: z.enum(CATEGORIAS),
    description: opc(1000),
    locationName: opc(120),
    url: enlace,
    budgetCents: importe,
    durationMinutes: z.number().int().min(1).max(100_000).nullish(),
    seasons: z.array(z.enum(ESTACIONES)).max(4),
    status: z.enum(["pending", "done"]),
    doneOn: fecha,
    rating: z.number().int().min(1).max(5).nullish(),
  }),
  aColumnas: (d) => ({
    title: d.title, category: d.category, description: vacio(d.description), locationName: vacio(d.locationName), url: nulo(d.url), budgetCents: nulo(d.budgetCents),
    durationMinutes: nulo(d.durationMinutes), seasons: d.seasons, status: d.status, doneOn: nulo(d.doneOn), rating: nulo(d.rating),
  }),
  aDatos: (f) => ({
    title: String(f["title"]), category: f["category"] as (typeof CATEGORIAS)[number], description: nulo(f["description"] as string | null),
    locationName: nulo(f["locationName"] as string | null), url: nulo(f["url"] as string | null), budgetCents: numeroONulo(f["budgetCents"]),
    durationMinutes: numeroONulo(f["durationMinutes"]), seasons: (f["seasons"] ?? []) as Array<(typeof ESTACIONES)[number]>, status: f["status"] as "pending" | "done",
    doneOn: nulo(f["doneOn"] as string | null), rating: numeroONulo(f["rating"]),
  }),
  descripcion: (d) => `el plan «${d.title}»`,
});

export const favoritos = definirEntidad({
  nombre: "plan_favorites",
  tabla: planFavorites,
  scopeFijo: "family",
  actividad: "nunca",
  soloDuenoEdita: true,
  schema: z.object({ planId: z.uuid() }),
  aColumnas: (d) => ({ planId: d.planId }),
  aDatos: (f) => ({ planId: String(f["planId"]) }),
  descripcion: () => "un favorito",
  async validarRelaciones(tx, v, d) {
    await exigirEnFamilia(tx, plans, v, d.planId);
  },
});

export const colecciones = definirEntidad({
  nombre: "plan_collections",
  tabla: planCollections,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({ name: texto(80), icon: texto(40) }),
  aColumnas: (d) => ({ name: d.name, icon: d.icon }),
  aDatos: (f) => ({ name: String(f["name"]), icon: String(f["icon"]) }),
  descripcion: (d) => `la colección «${d.name}»`,
});

export const planesEnColeccion = definirEntidad({
  nombre: "plan_collection_items",
  tabla: planCollectionItems,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({ collectionId: z.uuid(), planId: z.uuid() }),
  aColumnas: (d) => ({ collectionId: d.collectionId, planId: d.planId }),
  aDatos: (f) => ({ collectionId: String(f["collectionId"]), planId: String(f["planId"]) }),
  descripcion: () => "un plan de una colección",
  async validarRelaciones(tx, v, d) {
    const [c] = await tx
      .select({ id: planCollections.id })
      .from(planCollections)
      .where(and(eq(planCollections.id, d.collectionId), eq(planCollections.familyId, v.familyId), isNull(planCollections.deletedAt)))
      .limit(1);
    if (!c) throw prohibido();
    await exigirEnFamilia(tx, plans, v, d.planId);
  },
});
