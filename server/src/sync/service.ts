import type { Db, Viewer } from "../db/types.js";
import { peticionNoValida, prohibido } from "../lib/errors.js";
import { uuidv7 } from "../lib/uuid.js";
import * as auth from "../repos/auth-repo.js";
import * as repo from "../repos/sync-repo.js";
import type { EntidadSync, FilaEntidad, Json, Scope } from "./entidades.js";
import { ENTIDADES } from "./registro.js";

export interface Cambio {
  entity: string;
  id: string;
  op: "upsert" | "delete";
  baseVersion: number;
  data?: unknown;
}

export interface Registro {
  entity: string;
  id: string;
  version: number;
  serverSeq: number;
  ownerId: string;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
  data: Json;
}

export function aRegistro(entity: string, f: FilaEntidad): Registro {
  return {
    entity,
    id: f.id,
    version: f.version,
    serverSeq: f.serverSeq,
    ownerId: f.ownerId,
    createdAt: f.createdAt.toISOString(),
    updatedAt: f.updatedAt.toISOString(),
    deletedAt: f.deletedAt ? f.deletedAt.toISOString() : null,
    data: f.data,
  };
}

/** Clave duplicada de MySQL (errno 1062). Drizzle envuelve el error original en `cause`. */
function esDuplicado(e: unknown): boolean {
  const err = e as { errno?: number; cause?: { errno?: number } } | null;
  return err?.errno === 1062 || err?.cause?.errno === 1062;
}

function entidad(nombre: string): EntidadSync {
  const e = ENTIDADES.get(nombre);
  if (!e) throw peticionNoValida(`Tipo de registro desconocido: ${nombre.slice(0, 40)}.`);
  return e;
}

/** Ámbito de un registro nuevo o editado: fijo para la entidad, o el que pida el cliente. */
function ambitoDe(ent: EntidadSync, data: Json): Scope {
  if (ent.scopeFijo) return ent.scopeFijo;
  return data["scope"] === "family" ? "family" : "personal";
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
      const applied: Array<{ entity: string; id: string; version: number; serverSeq: number }> = [];
      const conflicts: Array<{ entity: string; id: string; server: Registro }> = [];

      const evento = async (ent: EntidadSync, accion: string, texto: string, entityId: string) => {
        await repo.insertarActividad(tx, {
          id: uuidv7(),
          familyId: viewer.familyId,
          actorId: viewer.userId,
          action: accion,
          entity: ent.nombre,
          entityId,
          summary: `${actor.displayName} ${texto}`.slice(0, 255),
          serverSeq: await repo.siguienteSeq(tx),
        });
      };

      for (const c of cambios) {
        const ent = entidad(c.entity);
        if (c.op === "upsert" && c.data === undefined) throw peticionNoValida("Falta `data` en un cambio de tipo upsert.");
        if (ent.soloServidor) throw prohibido();
        const t = ahora();
        const f = await ent.leerParaEscribir(tx, viewer.familyId, c.id);

        if (!f) {
          if (c.op === "delete") continue; // nada que borrar
          const data = ent.parsear(c.data);
          const scope = ambitoDe(ent, data);
          await ent.validarRelaciones?.(tx, viewer, data);
          const seq = await repo.siguienteSeq(tx);
          try {
            // `owner_id` y `family_id` salen siempre del token; nunca del cliente.
            await ent.insertar(
              tx,
              { id: c.id, familyId: viewer.familyId, ownerId: viewer.userId, scope, version: 1, serverSeq: seq, createdAt: t, updatedAt: t },
              data,
            );
          } catch (e) {
            if (esDuplicado(e)) throw prohibido(); // el id existe en otra familia
            throw e;
          }
          applied.push({ entity: ent.nombre, id: c.id, version: 1, serverSeq: seq });
          await ent.despuesDeGuardar?.(tx, viewer, c.id, data);
          if (scope === "family" && ent.actividad !== "nunca") {
            await evento(ent, "created", `${ent.verboAlta} ${ent.descripcion(data)}`, c.id);
          }
          continue;
        }

        // Registro personal de otro integrante: prohibido (y no se revela nada más).
        if ((f.scope === "personal" || ent.soloDuenoEdita) && f.ownerId !== viewer.userId) throw prohibido();

        if (f.deletedAt) {
          if (c.op === "delete") applied.push({ entity: ent.nombre, id: f.id, version: f.version, serverSeq: f.serverSeq });
          else conflicts.push({ entity: ent.nombre, id: f.id, server: aRegistro(ent.nombre, f) });
          continue;
        }
        if (c.baseVersion !== f.version) {
          conflicts.push({ entity: ent.nombre, id: f.id, server: aRegistro(ent.nombre, f) });
          continue;
        }

        const seq = await repo.siguienteSeq(tx);
        if (c.op === "delete") {
          await ent.actualizar(tx, f.id, { deletedAt: t, updatedAt: t, version: f.version + 1, serverSeq: seq });
          applied.push({ entity: ent.nombre, id: f.id, version: f.version + 1, serverSeq: seq });
          if (f.scope === "family" && ent.actividad === "siempre") {
            await evento(ent, "deleted", `ha borrado ${ent.descripcion(f.data)}`, f.id);
          }
          continue;
        }

        const data = ent.parsear(c.data);
        const scope = ambitoDe(ent, data);
        if (scope !== f.scope && f.ownerId !== viewer.userId) throw prohibido(); // solo el dueño cambia el ámbito
        await ent.validarRelaciones?.(tx, viewer, data);
        await ent.actualizar(tx, f.id, { scope, updatedAt: t, version: f.version + 1, serverSeq: seq }, data);
        applied.push({ entity: ent.nombre, id: f.id, version: f.version + 1, serverSeq: seq });
        await ent.despuesDeGuardar?.(tx, viewer, f.id, data);

        if (f.scope === "family" && scope === "personal") {
          // El otro integrante deja de poder ver el registro: se le avisa en el siguiente pull.
          for (const o of otros) {
            await repo.insertarRevocacion(tx, {
              id: uuidv7(),
              familyId: viewer.familyId,
              userId: o.userId,
              entity: ent.nombre,
              entityId: f.id,
              serverSeq: await repo.siguienteSeq(tx),
            });
          }
        } else if (scope === "family" && ent.actividad === "siempre") {
          const nuevo = f.scope === "personal";
          await evento(ent, nuevo ? "created" : "updated", `${nuevo ? ent.verboAlta : "ha editado"} ${ent.descripcion(data)}`, f.id);
        }
      }
      return { applied, conflicts };
    });
  }

  async function pull(viewer: Viewer, since: number, limit: number) {
    const [porEntidad, r, a] = await Promise.all([
      Promise.all([...ENTIDADES.values()].map(async (e) => (await e.desde(db, viewer, since, limit + 1)).map((f) => aRegistro(e.nombre, f)))),
      repo.revocacionesDesde(db, viewer, since, limit + 1),
      repo.actividadDesde(db, viewer, since, limit + 1),
    ]);
    type Item =
      | { seq: number; tipo: "c"; v: Registro }
      | { seq: number; tipo: "r"; v: { entity: string; id: string } }
      | { seq: number; tipo: "a"; v: repo.EventoFila };
    const todos: Item[] = [
      ...porEntidad.flat().map((v): Item => ({ seq: v.serverSeq, tipo: "c", v })),
      ...r.map((f): Item => ({ seq: f.serverSeq, tipo: "r", v: { entity: f.entity, id: f.entityId } })),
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
