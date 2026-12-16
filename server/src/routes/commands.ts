import type { FastifyInstance } from "fastify";
import { z } from "zod";
import type { ServicioAuth } from "../services/auth-service.js";
import type { ServicioCompra } from "../services/compra-service.js";
import { exigirSesion } from "./sesion.js";

// Comandos atómicos (docs/ARCHITECTURE.md §4.3): varias escrituras que deben ocurrir todas o ninguna.

const confirmarCompraSchema = z.object({
  purchaseId: z.uuid(),
  listId: z.uuid(),
  storeId: z.uuid().nullish(),
  date: z.iso.date(),
  totalCents: z.number().int().min(0).max(100_000_000_000).nullish(),
  paidScope: z.enum(["family", "personal"]),
  locationId: z.uuid().nullish(),
});

export function registrarComandos(app: FastifyInstance, auth: ServicioAuth, compra: ServicioCompra, jwtSecret: string): void {
  const sesion = { preHandler: exigirSesion(auth, jwtSecret) };

  app.post("/commands/confirm_purchase", sesion, async (request) => {
    return compra.confirmar(request.viewer, confirmarCompraSchema.parse(request.body));
  });
}
