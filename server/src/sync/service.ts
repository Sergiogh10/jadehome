import type { Db, Viewer } from "../db/types.js";
import { peticionNoValida, prohibido } from "../lib/errors.js";
import { uuidv7 } from "../lib/uuid.js";
import * as auth from "../repos/auth-repo.js";
import * as repo from "../repos/sync-repo.js";

export type Scope = "personal" | "family";
export interface TagData {
  name: string;
  color: string;
  scope: Scope;
}
export interface Cambio {
  entity: "tags";
  id: string;
  op: "upsert" | "delete";
  baseVersion: number;
  data?: TagData | undefined;
}

export interface Registro {
  entity: "tags";
  id: string;
  version: number;
  serverSeq: number;
  ownerId: string;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
  data: TagData;
}

export function aRegistro(f: repo.TagFila): Registro {
  return {
    entity: "tags",
    id: f.id,
    version: f.version,
    serverSeq: f.serverSeq,
    ownerId: f.ownerId,
    createdAt: f.createdAt.toISOString(),
    updatedAt: f.updatedAt.toISOString(),
    deletedAt: f.deletedAt ? f.deletedAt.toISOString() : null,
    data: { name: f.name, color: f.color, scope: f.scope },
  };
}

/** Clave duplicada de MySQL (errno 1062). Drizzle envuelve el error original en `cause`. */
function esDuplicado(e: unknown): boolean {
  const err = e as { errno?: number; cause?: { errno?: number } } | null;
  return err?.errno === 1062 || err?.cause?.errno === 1062;
}

export function crearServicioSync({ db, ahora = () => new Date() }: { db: Db; ahora?: () => Date }) {
  async function push(viewer: Viewer, cambios: Cambio[]) {
    // Todo o nada. La fila de la familia se bloquea: los `server_seq` se asignan y confirman en orden,
    // así ningún cliente puede saltarse un cambio que se confirmó más tarde con un número menor.
    return db.transaction(async (tx) => {
      await auth.bloquearFamilia(tx, viewer.familyId);
      const actor = await auth.usuarioPorId(tx, viewer.userId);
      if (!actor) throw prohibido();
      const miembros = await auth.miembrosDeFamilia(tx, viewer.familyId);
      const otros = miembros.filter((m) => m.userId !== viewer.userId);
      const applied: Array<{ entity: "tags"; id: string; version: number; serverSeq: number }> = [];
      const conflicts: Array<{ entity: "tags"; id: string; server: Registro }> = [];

      const evento = async (accion: string, texto: string, entityId: string) => {
        await repo.insertarActividad(tx, {
          id: uuidv7(),
          familyId: viewer.familyId,
          actorId: viewer.userId,
          action: accion,
          entity: "tags",
          entityId,
          summary: `${actor.displayName} ${texto}`.slice(0, 255),
          serverSeq: await repo.siguienteSeq(tx),
        });
      };

      for (const c of cambios) {
        if (c.op === "upsert" && !c.data) throw peticionNoValida("Falta `data` en un cambio de tipo upsert.");
        const t = ahora();
        const f = await repo.tagParaEscribir(tx, viewer.familyId, c.id);

        if (!f) {
          if (c.op === "delete") continue; // nada que borrar
          const data = c.data as TagData;
          const seq = await repo.siguienteSeq(tx);
          try {
            // `owner_id` y `family_id` salen siempre del token; nunca del cliente.
            await repo.insertarTag(tx, {
              id: c.id,
              familyId: viewer.familyId,
              ownerId: viewer.userId,
              scope: data.scope,
              name: data.name,
              color: data.color,
              version: 1,
              serverSeq: seq,
              createdAt: t,
              updatedAt: t,
            });
          } catch (e) {
            if (esDuplicado(e)) throw prohibido(); // el id existe en otra familia
            throw e;
          }
          applied.push({ entity: "tags", id: c.id, version: 1, serverSeq: seq });
          if (data.scope === "family") await evento("created", `ha creado la etiqueta «${data.name}»`, c.id);
          continue;
        }

        // Registro personal de otro integrante: prohibido (y no se revela nada más).
        if (f.scope === "personal" && f.ownerId !== viewer.userId) throw prohibido();

        if (f.deletedAt) {
          if (c.op === "delete") applied.push({ entity: "tags", id: f.id, version: f.version, serverSeq: f.serverSeq });
          else conflicts.push({ entity: "tags", id: f.id, server: aRegistro(f) });
          continue;
        }
        if (c.baseVersion !== f.version) {
          conflicts.push({ entity: "tags", id: f.id, server: aRegistro(f) });
          continue;
        }

        const seq = await repo.siguienteSeq(tx);
        if (c.op === "delete") {
          await repo.actualizarTag(tx, f.id, { deletedAt: t, updatedAt: t, version: f.version + 1, serverSeq: seq });
          applied.push({ entity: "tags", id: f.id, version: f.version + 1, serverSeq: seq });
          if (f.scope === "family") await evento("deleted", `ha borrado la etiqueta «${f.name}»`, f.id);
          continue;
        }

        const data = c.data as TagData;
        if (data.scope !== f.scope && f.ownerId !== viewer.userId) throw prohibido(); // solo el dueño cambia el ámbito
        await repo.actualizarTag(tx, f.id, {
          name: data.name,
          color: data.color,
          scope: data.scope,
          updatedAt: t,
          version: f.version + 1,
          serverSeq: seq,
        });
        applied.push({ entity: "tags", id: f.id, version: f.version + 1, serverSeq: seq });

        if (f.scope === "family" && data.scope === "personal") {
          // El otro integrante deja de poder ver el registro: se le avisa en el siguiente pull.
          for (const o of otros) {
            await repo.insertarRevocacion(tx, {
              id: uuidv7(),
              familyId: viewer.familyId,
              userId: o.userId,
              entity: "tags",
              entityId: f.id,
              serverSeq: await repo.siguienteSeq(tx),
            });
          }
        } else if (data.scope === "family") {
          const nuevo = f.scope === "personal";
          await evento(nuevo ? "created" : "updated", `${nuevo ? "ha creado" : "ha editado"} la etiqueta «${data.name}»`, f.id);
        }
      }
      return { applied, conflicts };
    });
  }

  async function pull(viewer: Viewer, since: number, limit: number) {
    const [t, r, a] = await Promise.all([
      repo.tagsDesde(db, viewer, since, limit + 1),
      repo.revocacionesDesde(db, viewer, since, limit + 1),
      repo.actividadDesde(db, viewer, since, limit + 1),
    ]);
    type Item =
      | { seq: number; tipo: "c"; v: Registro }
      | { seq: number; tipo: "r"; v: { entity: "tags"; id: string } }
      | { seq: number; tipo: "a"; v: repo.EventoFila };
    const todos: Item[] = [
      ...t.map((f): Item => ({ seq: f.serverSeq, tipo: "c", v: aRegistro(f) })),
      ...r.map((f): Item => ({ seq: f.serverSeq, tipo: "r", v: { entity: "tags", id: f.entityId } })),
      ...a.map((f): Item => ({ seq: f.serverSeq, tipo: "a", v: f })),
    ].sort((x, y) => x.seq - y.seq);
    const pagina = todos.slice(0, limit);
    return {
      changes: pagina.flatMap((i) => (i.tipo === "c" ? [i.v] : [])),
      revoked: pagina.flatMap((i) => (i.tipo === "r" ? [i.v] : [])),
      activity: pagina.flatMap((i) =>
        i.tipo === "a"
          ? [
              {
                id: i.v.id,
                actorId: i.v.actorId,
                action: i.v.action,
                entity: i.v.entity,
                entityId: i.v.entityId,
                summary: i.v.summary,
                createdAt: i.v.createdAt.toISOString(),
                serverSeq: i.v.serverSeq,
              },
            ]
          : [],
      ),
      next: pagina.length > 0 ? (pagina[pagina.length - 1] as Item).seq : since,
      hasMore: todos.length > limit,
    };
  }

  return { push, pull };
}

export type ServicioSync = ReturnType<typeof crearServicioSync>;
