import { and, asc, eq, gt, or } from "drizzle-orm";
import type { SQL } from "drizzle-orm";
import type { MySqlColumn, MySqlTable } from "drizzle-orm/mysql-core";
import type { ZodType } from "zod";
import type { Ejecutor, Viewer } from "../db/types.js";

// Registro de entidades sincronizables. El motor de sync (service.ts) no conoce ninguna tabla concreta:
// cada entidad declara aquí cómo se lee, se escribe y se describe. TODA lectura pasa por `visible()`,
// el filtro de ámbito de docs/PRIVACY.md §3.

export type Scope = "personal" | "family";
export type Json = Record<string, unknown>;

/** Columnas comunes de toda tabla sincronizable (docs/DATA_MODEL.md §1). */
export interface FilaComun {
  id: string;
  familyId: string;
  ownerId: string;
  scope: Scope;
  version: number;
  serverSeq: number;
  createdAt: Date;
  updatedAt: Date;
  deletedAt: Date | null;
}

export interface FilaEntidad extends FilaComun {
  data: Json;
}

export interface ComunesInsert {
  id: string;
  familyId: string;
  ownerId: string;
  scope: Scope;
  version: number;
  serverSeq: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface ComunesUpdate {
  version: number;
  serverSeq: number;
  updatedAt: Date;
  deletedAt?: Date;
  scope?: Scope;
}

/** Cuándo una entidad deja rastro en el centro de actividad familiar. */
export type PoliticaActividad = "siempre" | "solo-alta" | "nunca";

export interface EntidadSync {
  nombre: string;
  /** `family` si la entidad es siempre familiar; `null` si cada registro elige su ámbito. */
  scopeFijo: Scope | null;
  actividad: PoliticaActividad;
  /** Valida el `data` recibido. Lanza `ZodError` (→ 400) si no es válido. */
  parsear(data: unknown): Json;
  /** Texto para la actividad: «la etiqueta «Casa»». Nunca incluye datos personales. */
  descripcion(data: Json): string;
  /** Verbo del evento de alta en la actividad («ha creado», «ha completado»…). */
  verboAlta: string;
  leerParaEscribir(tx: Ejecutor, familyId: string, id: string): Promise<FilaEntidad | undefined>;
  insertar(tx: Ejecutor, comunes: ComunesInsert, data: Json): Promise<void>;
  actualizar(tx: Ejecutor, id: string, comunes: ComunesUpdate, data?: Json): Promise<void>;
  desde(ex: Ejecutor, v: Viewer, since: number, limit: number): Promise<FilaEntidad[]>;
  /** Comprueba que los ids a los que apunta el registro son de la misma familia. Lanza `prohibido()`. */
  validarRelaciones?(tx: Ejecutor, viewer: Viewer, data: Json): Promise<void>;
  /** Solo el servidor escribe estos registros (p. ej. `purchases`): un push del cliente es un 403. */
  soloServidor: boolean;
  /** Solo quien creó el registro puede editarlo o borrarlo, aunque el otro lo vea. */
  soloDuenoEdita: boolean;
  /** Reglas de servicio tras guardar un alta o edición (p. ej. la reposición de la despensa). */
  despuesDeGuardar?(tx: Ejecutor, viewer: Viewer, id: string, data: Json): Promise<void>;
}

/** Forma mínima que debe tener una tabla para sincronizarse. */
export type TablaSync = MySqlTable & {
  id: MySqlColumn;
  familyId: MySqlColumn;
  ownerId: MySqlColumn;
  scope: MySqlColumn;
  version: MySqlColumn;
  serverSeq: MySqlColumn;
  createdAt: MySqlColumn;
  updatedAt: MySqlColumn;
  deletedAt: MySqlColumn;
};

type FilaDb = FilaComun & Record<string, unknown>;

/** Familia del Viewer y (ámbito familiar o dueño). Incluye borrados lógicos: el pull necesita las lápidas. */
function visible(t: TablaSync, v: Viewer): SQL {
  return and(eq(t.familyId, v.familyId), or(eq(t.scope, "family"), eq(t.ownerId, v.userId))) as SQL;
}

interface Definicion<T extends TablaSync, D extends Json> {
  nombre: string;
  tabla: T;
  scopeFijo: Scope | null;
  actividad?: PoliticaActividad;
  schema: ZodType<D>;
  /** Columnas propias de la entidad a partir del `data` (sin las comunes). */
  aColumnas(d: D): Record<string, unknown>;
  /** `data` a partir de la fila (sin las comunes). */
  aDatos(fila: Record<string, unknown>): D;
  descripcion(d: D): string;
  verboAlta?: string;
  validarRelaciones?(tx: Ejecutor, viewer: Viewer, d: D): Promise<void>;
  soloServidor?: boolean;
  soloDuenoEdita?: boolean;
  despuesDeGuardar?(tx: Ejecutor, viewer: Viewer, id: string, d: D): Promise<void>;
}

export function definirEntidad<T extends TablaSync, D extends Json>(c: Definicion<T, D>): EntidadSync {
  const t = c.tabla;
  const validar = c.validarRelaciones;
  const despues = c.despuesDeGuardar;
  const aEntidad = (f: FilaDb): FilaEntidad => ({
    id: f.id,
    familyId: f.familyId,
    ownerId: f.ownerId,
    scope: c.scopeFijo ?? f.scope,
    version: f.version,
    serverSeq: f.serverSeq,
    createdAt: f.createdAt,
    updatedAt: f.updatedAt,
    deletedAt: f.deletedAt,
    data: c.aDatos(f),
  });

  return {
    nombre: c.nombre,
    scopeFijo: c.scopeFijo,
    actividad: c.actividad ?? "siempre",
    parsear: (data) => c.schema.parse(data),
    descripcion: (data) => c.descripcion(data as D),
    verboAlta: c.verboAlta ?? "ha creado",

    async leerParaEscribir(tx, familyId, id) {
      const [f] = await tx
        .select()
        .from(t as MySqlTable)
        .where(and(eq(t.id, id), eq(t.familyId, familyId)))
        .limit(1)
        .for("update");
      return f ? aEntidad(f as unknown as FilaDb) : undefined;
    },

    async insertar(tx, comunes, data) {
      const valores = { ...c.aColumnas(data as D), ...comunes };
      await tx.insert(t as MySqlTable).values(valores as T["$inferInsert"]);
    },

    async actualizar(tx, id, comunes, data) {
      const valores = { ...(data ? c.aColumnas(data as D) : {}), ...comunes };
      await tx.update(t as MySqlTable).set(valores as Partial<T["$inferInsert"]>).where(eq(t.id, id));
    },

    async desde(ex, v, since, limit) {
      const filas = await ex
        .select()
        .from(t as MySqlTable)
        .where(and(visible(t, v), gt(t.serverSeq, since)))
        .orderBy(asc(t.serverSeq))
        .limit(limit);
      return (filas as unknown as FilaDb[]).map(aEntidad);
    },

    soloServidor: c.soloServidor ?? false,
    soloDuenoEdita: c.soloDuenoEdita ?? false,
    ...(despues ? { despuesDeGuardar: (tx: Ejecutor, viewer: Viewer, id: string, data: Json) => despues(tx, viewer, id, data as D) } : {}),
    ...(validar ? { validarRelaciones: (tx: Ejecutor, viewer: Viewer, data: Json) => validar(tx, viewer, data as D) } : {}),
  };
}
