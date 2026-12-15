import type { FastifyInstance } from "fastify";
import type { ServicioAuth } from "../services/auth-service.js";
import type { ServicioSync } from "../sync/service.js";
import { pullQuerySchema, pushSchema } from "./schemas.js";
import { exigirSesion } from "./sesion.js";

export function registrarSync(app: FastifyInstance, auth: ServicioAuth, sync: ServicioSync, jwtSecret: string): void {
  const sesion = { preHandler: exigirSesion(auth, jwtSecret) };

  app.post("/sync/push", sesion, async (request) => {
    const { changes } = pushSchema.parse(request.body);
    return sync.push(request.viewer, changes);
  });

  app.get("/sync/pull", sesion, async (request) => {
    const { since, limit } = pullQuerySchema.parse(request.query);
    return sync.pull(request.viewer, since, limit);
  });
}
