import type { FastifyInstance } from "fastify";
import type { ServicioAuth } from "../services/auth-service.js";
import { aceptarInvitacionSchema, loginSchema, recuperarSchema, refreshSchema } from "./schemas.js";
import { exigirSesion } from "./sesion.js";

export function registrarAuth(app: FastifyInstance, auth: ServicioAuth, jwtSecret: string, maxPorMinuto: number): void {
  const LIMITE = { config: { rateLimit: { max: maxPorMinuto, timeWindow: "1 minute" } } };
  const sesion = exigirSesion(auth, jwtSecret);

  app.post("/auth/login", LIMITE, async (request) => auth.login(loginSchema.parse(request.body)));

  app.post("/auth/refresh", LIMITE, async (request) => {
    const { refreshToken } = refreshSchema.parse(request.body);
    return auth.refrescar(refreshToken);
  });

  app.post("/auth/logout", { ...LIMITE, preHandler: sesion }, async (request, reply) => {
    const { refreshToken } = refreshSchema.parse(request.body);
    await auth.cerrarSesionConToken(request.viewer, request.sessionId, refreshToken);
    return reply.code(204).send();
  });

  app.post("/auth/accept-invitation", LIMITE, async (request, reply) => {
    const resultado = await auth.aceptarInvitacion(aceptarInvitacionSchema.parse(request.body));
    return reply.code(201).send(resultado);
  });

  app.post("/auth/recover", LIMITE, async (request) => {
    const recoveryCode = await auth.recuperar(recuperarSchema.parse(request.body));
    return { recoveryCode };
  });
}
