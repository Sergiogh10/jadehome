import { and, asc, eq, gt } from "drizzle-orm";
import type { Ejecutor, Viewer } from "../db/types.js";
import { activityEvents, syncRevocations, syncSequence } from "../db/schema.js";

// Repositorio de sync: lo común a todas las entidades. La lectura y escritura de cada tabla vive en
// sync/entidades.ts, y allí TODA lectura pasa por el filtro de ámbito de docs/PRIVACY.md §3.

export type EventoFila = typeof activityEvents.$inferSelect;

/** Siguiente `server_seq`. Debe llamarse dentro de la transacción de push, con la familia bloqueada. */
export async function siguienteSeq(tx: Ejecutor): Promise<number> {
  const [res] = await tx.insert(syncSequence).values({});
  return Number(res.insertId);
}

export async function insertarRevocacion(tx: Ejecutor, fila: typeof syncRevocations.$inferInsert): Promise<void> {
  await tx.insert(syncRevocations).values(fila);
}

export async function insertarActividad(tx: Ejecutor, fila: typeof activityEvents.$inferInsert): Promise<void> {
  await tx.insert(activityEvents).values(fila);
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
