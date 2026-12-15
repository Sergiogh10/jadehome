import type { FastifyRequest } from "fastify";
import { verificarAccessToken } from "../auth/tokens.js";
import type { Viewer } from "../db/types.js";
import { noAutorizado } from "../lib/errors.js";
import type { ServicioAuth } from "../services/auth-service.js";

declare module "fastify" {
  interface FastifyRequest {
    viewer: Viewer;
    sessionId: string;
  }
}

/** `preHandler` que exige un access token válido y una sesión abierta. */
export function exigirSesion(auth: ServicioAuth, jwtSecret: string) {
  return async (request: FastifyRequest): Promise<void> => {
    const cabecera = request.headers.authorization;
    if (!cabecera?.startsWith("Bearer ")) throw noAutorizado();
    const claims = verificarAccessToken(cabecera.slice(7), jwtSecret);
    if (!claims) throw noAutorizado();
    const viewer: Viewer = { userId: claims.sub, familyId: claims.fam };
    if (!(await auth.sesionVigente(viewer, claims.sid))) throw noAutorizado();
    request.viewer = viewer;
    request.sessionId = claims.sid;
  };
}
