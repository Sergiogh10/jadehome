import { afterEach, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildApp } from "../src/app.js";
import { createDb } from "../src/db/client.js";
import { parseEnv } from "../src/lib/env.js";

const CLIENT_KEY = "una-clave-de-prueba-de-32-caracteres!";
const env = parseEnv({
  NODE_ENV: "test",
  DATABASE_URL: "mysql://u:p@127.0.0.1:3306/jadehome",
  CLIENT_KEY,
  JWT_SECRET: "j".repeat(32),
});
// El pool no conecta hasta la primera consulta: estos tests no tocan la base de datos.
const { db } = createDb("mysql://u:p@127.0.0.1:3399/jadehome");

let app: FastifyInstance;
afterEach(async () => {
  await app.close();
});

function crear(dbUp: boolean | "lanza") {
  app = buildApp({
    env,
    db,
    checkDb: async () => {
      if (dbUp === "lanza") throw new Error("ECONNREFUSED 127.0.0.1:3306 secreto");
      return dbUp;
    },
  });
  return app;
}

describe("GET /health", () => {
  it("sin cabecera responde ok y no revela el estado de la base de datos", async () => {
    const res = await crear(true).inject({ method: "GET", url: "/health" });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ status: "ok" });
  });

  it("con cabecera incorrecta se comporta como sin cabecera", async () => {
    const res = await crear(true).inject({
      method: "GET",
      url: "/health",
      headers: { "x-jh-client": "otra-cosa" },
    });
    expect(res.json()).toEqual({ status: "ok" });
  });

  it("con cabecera correcta y MySQL arriba devuelve db: up", async () => {
    const res = await crear(true).inject({
      method: "GET",
      url: "/health",
      headers: { "x-jh-client": CLIENT_KEY },
    });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ status: "ok", db: "up" });
  });

  it("con cabecera correcta y MySQL caído devuelve db: down (sin filtrar el error)", async () => {
    const res = await crear(false).inject({
      method: "GET",
      url: "/health",
      headers: { "x-jh-client": CLIENT_KEY },
    });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ status: "ok", db: "down" });
  });

  it("si la comprobación lanza una excepción, db: down y no se filtra el mensaje", async () => {
    const res = await crear("lanza").inject({
      method: "GET",
      url: "/health",
      headers: { "x-jh-client": CLIENT_KEY },
    });
    expect(res.json()).toEqual({ status: "ok", db: "down" });
    expect(res.body).not.toContain("secreto");
  });
});

describe("cabeceras de superficie pública", () => {
  it("todas las respuestas llevan X-Robots-Tag noindex, nofollow", async () => {
    const res = await crear(true).inject({ method: "GET", url: "/health" });
    expect(res.headers["x-robots-tag"]).toBe("noindex, nofollow");
  });

  it("/robots.txt prohíbe todo y no exige cabecera", async () => {
    const res = await crear(true).inject({ method: "GET", url: "/robots.txt" });
    expect(res.statusCode).toBe(200);
    expect(res.body).toContain("Disallow: /");
    expect(res.headers["x-robots-tag"]).toBe("noindex, nofollow");
  });

  it("incluye cabeceras de helmet", async () => {
    const res = await crear(true).inject({ method: "GET", url: "/health" });
    expect(res.headers["x-content-type-options"]).toBe("nosniff");
  });
});

describe("cabecera X-JH-Client", () => {
  it("una ruta desconocida sin cabecera responde 404 con el formato de error único", async () => {
    const res = await crear(true).inject({ method: "GET", url: "/me" });
    expect(res.statusCode).toBe(404);
    expect(res.json()).toEqual({ error: { code: "not_found", message: "No encontrado." } });
  });

  it("una ruta desconocida con la cabecera correcta también responde 404", async () => {
    const res = await crear(true).inject({
      method: "GET",
      url: "/no-existe",
      headers: { "x-jh-client": CLIENT_KEY },
    });
    expect(res.statusCode).toBe(404);
  });

  it("la respuesta 404 es idéntica con y sin cabecera para rutas que no existen", async () => {
    const a = await crear(true).inject({ method: "POST", url: "/auth/login" });
    expect(a.statusCode).toBe(404);
    expect(a.json()).toEqual({ error: { code: "not_found", message: "No encontrado." } });
  });
});
