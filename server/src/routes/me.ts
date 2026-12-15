import type { FastifyInstance } from "fastify";
import type { ServicioAuth } from "../services/auth-service.js";
import { actualizarMeSchema, idParamSchema } from "./schemas.js";
import { exigirSesion } from "./sesion.js";

export function registrarMe(app: FastifyInstance, auth: ServicioAuth, jwtSecret: string): void {
  const sesion = { preHandler: exigirSesion(auth, jwtSecret) };

  app.get("/me", sesion, async (request) => auth.yo(request.viewer));

  app.patch("/me", sesion, async (request) =>
    auth.cambiarNombre(request.viewer, actualizarMeSchema.parse(request.body).displayName),
  );

  app.post("/family/invitations", sesion, async (request, reply) => {
    const { code, expiresAt } = await auth.crearInvitacion(request.viewer);
    return reply.code(201).send({ code, expiresAt });
  });

  app.get("/sessions", sesion, async (request) => auth.sesiones(request.viewer, request.sessionId));

  app.delete("/sessions/:id", sesion, async (request, reply) => {
    const { id } = idParamSchema.parse(request.params);
    await auth.cerrarSesion(request.viewer, id);
    return reply.code(204).send();
  });
}
