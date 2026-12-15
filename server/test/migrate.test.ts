import { afterAll, describe, expect, it } from "vitest";
import { createDb } from "../src/db/client.js";
import { aplicarMigraciones } from "../src/db/migrate.js";
import { URL_PRUEBAS } from "./helpers/global-setup.js";

const { pool, close } = createDb(URL_PRUEBAS);
afterAll(() => close());

describe("migraciones al arrancar", () => {
  it("crean todas las tablas de la fase 1", async () => {
    const [filas] = await pool.query("SELECT table_name AS t FROM information_schema.tables WHERE table_schema = DATABASE()");
    const tablas = (filas as Array<{ t: string }>).map((f) => f.t);
    for (const t of ["users", "families", "family_members", "invitations", "refresh_tokens", "sync_sequence", "sync_revocations", "tags", "activity_events"]) {
      expect(tablas).toContain(t);
    }
  });

  it("son idempotentes y pueden lanzarse a la vez sin chocar (bloqueo de MySQL)", async () => {
    await Promise.all([aplicarMigraciones(pool), aplicarMigraciones(pool), aplicarMigraciones(pool)]);
    const [lock] = await pool.query("SELECT IS_FREE_LOCK('jadehome_migraciones') AS libre");
    expect((lock as Array<{ libre: number }>)[0]?.libre).toBe(1);
  });
});
