import { fileURLToPath } from "node:url";
import { drizzle } from "drizzle-orm/mysql2";
import { migrate } from "drizzle-orm/mysql2/migrator";
import type { Pool } from "mysql2/promise";

const BLOQUEO = "jadehome_migraciones";
const CARPETA = fileURLToPath(new URL("../../drizzle", import.meta.url));

/**
 * Aplica las migraciones pendientes. El bloqueo de MySQL evita que dos procesos
 * (p. ej. dos arranques seguidos en Hostinger) migren a la vez.
 */
export async function aplicarMigraciones(pool: Pool, carpeta: string = CARPETA): Promise<void> {
  const conexion = await pool.getConnection();
  try {
    const [filas] = await conexion.query("SELECT GET_LOCK(?, 30) AS ok", [BLOQUEO]);
    const ok = (filas as Array<{ ok: number | null }>)[0]?.ok;
    if (ok !== 1) throw new Error("No se pudo obtener el bloqueo de migraciones.");
    await migrate(drizzle(pool), { migrationsFolder: carpeta });
  } finally {
    await conexion.query("SELECT RELEASE_LOCK(?)", [BLOQUEO]).catch(() => undefined);
    conexion.release();
  }
}
