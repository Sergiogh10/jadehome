import { createHash, timingSafeEqual } from "node:crypto";
import Fastify, { LogController, type FastifyInstance } from "fastify";
import helmet from "@fastify/helmet";
import type { Env } from "./lib/env.js";
import { registrarHealth } from "./routes/health.js";

declare module "fastify" {
  interface FastifyRequest {
    clienteAutorizado: boolean;
  }
}

export interface Dependencias {
  env: Env;
  checkDb: () => Promise<boolean>;
  /** Para `contract:check`: se llama por cada ruta registrada. */
  onRoute?: (metodo: string, url: string) => void;
}

const RUTAS_PUBLICAS = new Set(["/health", "/robots.txt"]);
const NO_ENCONTRADO = { error: { code: "not_found", message: "No encontrado." } };

function mismaClave(recibida: string | undefined, esperada: string): boolean {
  if (recibida === undefined) return false;
  const a = createHash("sha256").update(recibida).digest();
  const b = createHash("sha256").update(esperada).digest();
  return timingSafeEqual(a, b);
}

export function buildApp({ env, checkDb, onRoute }: Dependencias): FastifyInstance {
  const app = Fastify({
    // Sin datos personales en logs: no se registran cabeceras ni cuerpos.
    logger: env.NODE_ENV === "test" ? false : { level: "info", redact: ["req.headers"] },
    logController: new LogController({ disableRequestLogging: true }),
  });

  if (onRoute) {
    app.addHook("onRoute", (r) => {
      for (const m of [r.method].flat()) onRoute(m, r.url);
    });
  }

  app.decorateRequest("clienteAutorizado", false);

  void app.register(helmet);

  app.addHook("onRequest", async (request, reply) => {
    reply.header("X-Robots-Tag", "noindex, nofollow");
    const cabecera = request.headers["x-jh-client"];
    const valor = Array.isArray(cabecera) ? cabecera[0] : cabecera;
    request.clienteAutorizado = mismaClave(valor, env.CLIENT_KEY);

    const ruta = request.url.split("?")[0] ?? "";
    if (!request.clienteAutorizado && !RUTAS_PUBLICAS.has(ruta)) {
      // 404 y no 401, para no confirmar que existe una API (docs/PRIVACY.md §7).
      return reply.code(404).send(NO_ENCONTRADO);
    }
    return undefined;
  });

  app.get("/robots.txt", async (_request, reply) => {
    return reply.type("text/plain").send("User-agent: *\nDisallow: /\n");
  });

  registrarHealth(app, { checkDb });

  app.setNotFoundHandler((_request, reply) => reply.code(404).send(NO_ENCONTRADO));

  app.setErrorHandler((error, request, reply) => {
    // Nunca se devuelven trazas ni SQL. Solo se registra el código, sin datos.
    request.log.error({ code: (error as { code?: string }).code }, "error no controlado");
    const status =
      typeof (error as { statusCode?: number }).statusCode === "number" &&
      (error as { statusCode: number }).statusCode < 500
        ? (error as { statusCode: number }).statusCode
        : 500;
    const mensaje = status === 500 ? "Error interno del servidor." : "Petición no válida.";
    return reply.code(status).send({ error: { code: status === 500 ? "internal" : "bad_request", message: mensaje } });
  });

  return app;
}
