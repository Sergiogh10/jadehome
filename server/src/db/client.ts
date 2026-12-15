import { drizzle } from "drizzle-orm/mysql2";
import { sql } from "drizzle-orm";
import { createPool } from "mysql2/promise";

export function createDb(databaseUrl: string) {
  // Pocas conexiones: el hosting compartido limita las conexiones MySQL.
  const pool = createPool({ uri: databaseUrl, connectionLimit: 4, connectTimeout: 3000, timezone: "Z" });
  const db = drizzle(pool);

  /** true si MySQL responde a `SELECT 1`. Nunca lanza. */
  async function ping(): Promise<boolean> {
    try {
      await db.execute(sql`SELECT 1`);
      return true;
    } catch {
      return false;
    }
  }

  return { db, pool, ping, close: () => pool.end() };
}
