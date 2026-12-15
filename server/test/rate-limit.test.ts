import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { CABECERA, crearEntorno } from "./helpers/entorno.js";

const e = crearEntorno({ limiteAuth: 5 });
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

describe("límite de peticiones en /auth/*", () => {
  it("responde 429 con el formato de error único al superar el límite", async () => {
    const intentar = () =>
      e.app.inject({ method: "POST", url: "/auth/login", headers: CABECERA, payload: { email: "nadie@example.com", password: "x", deviceName: "d" } });
    for (let i = 0; i < 5; i++) expect((await intentar()).statusCode).toBe(401);
    const res = await intentar();
    expect(res.statusCode).toBe(429);
    expect(res.json()).toEqual({ error: { code: "rate_limited", message: "Demasiadas peticiones. Espera un momento." } });
  });

  it("no limita /health ni las rutas fuera de /auth", async () => {
    for (let i = 0; i < 20; i++) expect((await e.app.inject({ method: "GET", url: "/health" })).statusCode).toBe(200);
  });
});
