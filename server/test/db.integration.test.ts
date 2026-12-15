import { afterAll, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { createDb } from "../src/db/client.js";
import { parseEnv } from "../src/lib/env.js";

// Requiere `docker compose up -d` en la raíz del repo.
const URL_LOCAL = process.env["DATABASE_URL"] ?? "mysql://jadehome:jadehome_dev@127.0.0.1:3306/jadehome";
const CLIENT_KEY = "una-clave-de-prueba-de-32-caracteres!";

const buena = createDb(URL_LOCAL);
const mala = createDb("mysql://jadehome:mal@127.0.0.1:3399/jadehome");
afterAll(async () => {
  await buena.close();
  await mala.close();
});

describe("conexión a MySQL (Drizzle + mysql2)", () => {
  it("ping responde true con la base local", async () => {
    expect(await buena.ping()).toBe(true);
  });

  it("ping responde false (sin lanzar) si MySQL no está", async () => {
    expect(await mala.ping()).toBe(false);
  });

  it("/health con cabecera correcta refleja el estado real de MySQL", async () => {
    const env = parseEnv({ NODE_ENV: "test", DATABASE_URL: URL_LOCAL, CLIENT_KEY, JWT_SECRET: "j".repeat(32) });
    const app = buildApp({ env, checkDb: buena.ping, db: buena.db });
    const res = await app.inject({ method: "GET", url: "/health", headers: { "x-jh-client": CLIENT_KEY } });
    expect(res.json()).toEqual({ status: "ok", db: "up" });
    await app.close();
  });
});
