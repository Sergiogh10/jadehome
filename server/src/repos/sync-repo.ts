import { and, asc, eq, gt, or } from "drizzle-orm";
import type { SQL } from "drizzle-orm";
import type { Ejecutor, Viewer } from "../db/types.js";
import { activityEvents, syncRevocations, syncSequence, tags } from "../db/schema.js";

// Repositorio de sync. TODA lectura pasa por `visible()`: el filtro de ámbito de docs/PRIVACY.md §3.

export type TagFila = typeof tags.$inferSelect;
export type EventoFila = typeof activityEvents.$inferSelect;

/** Familia del Viewer y (ámbito familiar o dueño). Incluye borrados lógicos: el pull necesita las lápidas. */
function visible(t: { familyId: typeof tags.familyId; scope: typeof tags.scope; ownerId: typeof tags.ownerId }, v: Viewer): SQL {
  return and(eq(t.familyId, v.familyId), or(eq(t.scope, "family"), eq(t.ownerId, v.userId))) as SQL;
}

/** Siguiente `server_seq`. Debe llamarse dentro de la transacción de push, con la familia bloqueada. */
export async function siguienteSeq(tx: Ejecutor): Promise<number> {
  const [res] = await tx.insert(syncSequence).values({});
  return Number(res.insertId);
}

/** Lee un tag de la familia del Viewer (sin filtrar por ámbito: el servicio decide el 403) y lo bloquea. */
export async function tagParaEscribir(tx: Ejecutor, familyId: string, id: string): Promise<TagFila | undefined> {
  const [t] = await tx
    .select()
    .from(tags)
    .where(and(eq(tags.id, id), eq(tags.familyId, familyId)))
    .limit(1)
    .for("update");
  return t;
}

export async function insertarTag(tx: Ejecutor, fila: typeof tags.$inferInsert): Promise<void> {
  await tx.insert(tags).values(fila);
}

export async function actualizarTag(tx: Ejecutor, id: string, cambios: Partial<typeof tags.$inferInsert>): Promise<void> {
  await tx.update(tags).set(cambios).where(eq(tags.id, id));
}

export async function insertarRevocacion(tx: Ejecutor, fila: typeof syncRevocations.$inferInsert): Promise<void> {
  await tx.insert(syncRevocations).values(fila);
}

export async function insertarActividad(tx: Ejecutor, fila: typeof activityEvents.$inferInsert): Promise<void> {
  await tx.insert(activityEvents).values(fila);
}

export async function tagsDesde(ex: Ejecutor, v: Viewer, since: number, limit: number): Promise<TagFila[]> {
  return ex
    .select()
    .from(tags)
    .where(and(visible(tags, v), gt(tags.serverSeq, since)))
    .orderBy(asc(tags.serverSeq))
    .limit(limit);
}

export async function revocacionesDesde(ex: Ejecutor, v: Viewer, since: number, limit: number) {
  return ex
    .select()
    .from(syncRevocations)
    .where(and(eq(syncRevocations.userId, v.userId), eq(syncRevocations.familyId, v.familyId), gt(syncRevocations.serverSeq, since)))
    .orderBy(asc(syncRevocations.serverSeq))
    .limit(limit);
}

/** La actividad es siempre familiar: la ve toda la familia. */
export async function actividadDesde(ex: Ejecutor, v: Viewer, since: number, limit: number): Promise<EventoFila[]> {
  return ex
    .select()
    .from(activityEvents)
    .where(and(eq(activityEvents.familyId, v.familyId), gt(activityEvents.serverSeq, since)))
    .orderBy(asc(activityEvents.serverSeq))
    .limit(limit);
}
