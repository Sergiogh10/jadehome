import { configurarCifrado } from "./lib/cifrado.js";
import { createHash, timingSafeEqual } from "node:crypto";
import Fastify, { LogController, type FastifyInstance } from "fastify";
import helmet from "@fastify/helmet";
import rateLimit from "@fastify/rate-limit";
import { ZodError } from "zod";
import type { Db } from "./db/types.js";
import { ErrorApi } from "./lib/errors.js";
import { crearServicioArchivos } from "./files/files-service.js";
import { registrarArchivos } from "./routes/files.js";
import type { Env } from "./lib/env.js";
import { registrarAuth } from "./routes/auth.js";
import { registrarComandos } from "./routes/commands.js";
import { registrarHealth } from "./routes/health.js";
import { registrarMe } from "./routes/me.js";
import { registrarSync } from "./routes/sync.js";
import { crearServicioAuth } from "./services/auth-service.js";
import { crearServicioCocina } from "./services/cocina-service.js";
import { crearServicioCompra } from "./services/compra-service.js";
import { crearServicioSync } from "./sync/service.js";

declare module "fastify" {
  interface FastifyRequest {
    clienteAutorizado: boolean;
  }
}

export interface Dependencias {
  env: Env;
  checkDb: () => Promise<boolean>;
  db: Db;
  /** Coste de scrypt (solo los tests lo bajan). */
  costeScrypt?: number;
  /** Peticiones por minuto y por IP en /auth/* (docs/PRIVACY.md §6: 60). */
  limiteAuthPorMinuto?: number;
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

export function buildApp({ env, checkDb, db, costeScrypt, limiteAuthPorMinuto = 60, onRoute }: Dependencias): FastifyInstance {
  const app = Fastify({
    // Detrás del proxy de Hostinger: se confía solo en un salto para obtener la IP real del cliente.
    trustProxy: (_direccion: string, salto: number) => salto === 0,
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

  configurarCifrado(env.FIELD_ENCRYPTION_KEY);
  const auth = crearServicioAuth({ db, jwtSecret: env.JWT_SECRET, ...(costeScrypt ? { costeScrypt } : {}) });
  const sync = crearServicioSync({ db });
  const compra = crearServicioCompra({ db });
  const cocina = crearServicioCocina({ db });
  // En local, si no se dice otra cosa, las fotos van a `server/.files`. En producción hace falta FILES_DIR.
  const archivos = crearServicioArchivos({ db, directorio: env.FILES_DIR ?? (env.NODE_ENV === "production" ? undefined : ".files") });
  // El límite de peticiones se registra antes que las rutas que lo usan.
  void app.register(async (api) => {
    await api.register(rateLimit, {
      global: false,
      errorResponseBuilder: () => new ErrorApi(429, "rate_limited", "Demasiadas peticiones. Espera un momento."),
    });
    registrarAuth(api, auth, env.JWT_SECRET, limiteAuthPorMinuto);
    registrarMe(api, auth, env.JWT_SECRET);
    registrarSync(api, auth, sync, env.JWT_SECRET);
    registrarComandos(api, auth, compra, cocina, env.JWT_SECRET);
    registrarArchivos(api, auth, archivos, env.JWT_SECRET);
  });

  app.setNotFoundHandler((_request, reply) => reply.code(404).send(NO_ENCONTRADO));

  app.setErrorHandler((error, request, reply) => {
    if (error instanceof ErrorApi) {
      return reply.code(error.status).send({ error: { code: error.code, message: error.message } });
    }
    if (error instanceof ZodError) {
      return reply.code(400).send({ error: { code: "bad_request", message: "Petición no válida." } });
    }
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
