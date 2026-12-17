import { and, eq, or } from "drizzle-orm";
import { attachments } from "../db/schema.js";
import type { Db, Viewer } from "../db/types.js";

export interface Archivo {
  id: string;
  storageKey: string;
  mime: string;
  ownerId: string;
  familyId: string;
}

export interface NuevoArchivo {
  id: string;
  mime: string;
  sizeBytes: number;
  storageKey: string;
}

export function crearRepoArchivos(db: Db) {
  return {
    /** Solo lo que este usuario puede ver: lo familiar de su familia o lo suyo (docs/PRIVACY.md §3). */
    async visible(v: Viewer, id: string): Promise<Archivo | undefined> {
      const [f] = await db
        .select()
        .from(attachments)
        .where(and(eq(attachments.id, id), eq(attachments.familyId, v.familyId), or(eq(attachments.scope, "family"), eq(attachments.ownerId, v.userId))))
        .limit(1);
      return f;
    },
    /** Sin filtro de ámbito, solo para saber si un id ya está cogido; nunca se devuelve su contenido. */
    async existe(id: string): Promise<boolean> {
      const [f] = await db.select({ id: attachments.id }).from(attachments).where(eq(attachments.id, id)).limit(1);
      return f !== undefined;
    },
    async crear(v: Viewer, a: NuevoArchivo): Promise<void> {
      await db.insert(attachments).values({ ...a, familyId: v.familyId, ownerId: v.userId, scope: "family", createdAt: new Date() });
    },
  };
}
