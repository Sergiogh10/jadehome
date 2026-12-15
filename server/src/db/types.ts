import type { MySql2Database } from "drizzle-orm/mysql2";

export type Db = MySql2Database<Record<string, never>>;
export type Tx = Parameters<Parameters<Db["transaction"]>[0]>[0];
/** Base de datos o transacción. */
export type Ejecutor = Db | Tx;

/** Quién pide los datos. Todo repositorio de negocio lo exige (docs/PRIVACY.md §3). */
export interface Viewer {
  userId: string;
  familyId: string;
}
