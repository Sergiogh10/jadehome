import { aplicarMigraciones } from "../../src/db/migrate.js";
import { createDb } from "../../src/db/client.js";

export const URL_PRUEBAS =
  process.env["TEST_DATABASE_URL"] ?? "mysql://jadehome:jadehome_dev@127.0.0.1:3306/jadehome_test";

/** Deja `jadehome_test` con el esquema actual y vacía. Requiere `docker compose up -d`. */
export default async function setup(): Promise<void> {
  const { pool, close } = createDb(URL_PRUEBAS);
  try {
    const [filas] = await pool.query("SELECT table_name AS t FROM information_schema.tables WHERE table_schema = DATABASE()");
    await pool.query("SET FOREIGN_KEY_CHECKS = 0");
    for (const f of filas as Array<{ t: string }>) await pool.query(`DROP TABLE IF EXISTS \`${f.t}\``);
    await aplicarMigraciones(pool);
  } finally {
    await close();
  }
}
