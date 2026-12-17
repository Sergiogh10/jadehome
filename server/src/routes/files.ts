import type { FastifyInstance } from "fastify";
import { z } from "zod";
import { MAX_BYTES_FOTO, type ServicioArchivos } from "../files/files-service.js";
import type { ServicioAuth } from "../services/auth-service.js";
import { exigirSesion } from "./sesion.js";

const parametros = z.object({ id: z.uuid() });

export function registrarArchivos(app: FastifyInstance, auth: ServicioAuth, archivos: ServicioArchivos, jwtSecret: string): void {
  // La sesión se comprueba antes de leer el cuerpo, para no tragarse megas de quien no ha entrado.
  const sesion = exigirSesion(auth, jwtSecret);

  app.addContentTypeParser("image/jpeg", { parseAs: "buffer" }, (_request, body, done) => done(null, body));

  app.put("/files/:id", { onRequest: sesion, bodyLimit: MAX_BYTES_FOTO }, async (request, reply) => {
    const { id } = parametros.parse(request.params);
    await archivos.subir(request.viewer, id, z.instanceof(Buffer).parse(request.body));
    return reply.code(204).send();
  });

  app.get("/files/:id", { onRequest: sesion }, async (request, reply) => {
    const { id } = parametros.parse(request.params);
    const { mime, contenido } = await archivos.leer(request.viewer, id);
    return reply.header("Cache-Control", "private, no-store").type(mime).send(contenido);
  });
}
