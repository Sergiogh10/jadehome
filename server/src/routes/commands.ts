import type { FastifyInstance } from "fastify";
import { z } from "zod";
import type { ServicioAuth } from "../services/auth-service.js";
import type { ServicioCocina } from "../services/cocina-service.js";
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

const cocinarSchema = z.object({
  entryId: z.uuid(),
  consumption: z
    .array(
      z.object({
        pantryItemId: z.uuid(),
        amount: z.number().min(0).max(1_000_000_000).nullish(),
        level: z.enum(["available", "low", "out"]).nullish(),
      }),
    )
    .max(100),
});

const generarCompraSchema = z.object({ from: z.iso.date(), to: z.iso.date(), listId: z.uuid().nullish() });

export function registrarComandos(app: FastifyInstance, auth: ServicioAuth, compra: ServicioCompra, cocina: ServicioCocina, jwtSecret: string): void {
  const sesion = { preHandler: exigirSesion(auth, jwtSecret) };

  app.post("/commands/confirm_purchase", sesion, async (request) => {
    return compra.confirmar(request.viewer, confirmarCompraSchema.parse(request.body));
  });

  app.post("/commands/cook_meal", sesion, async (request) => {
    return cocina.cocinar(request.viewer, cocinarSchema.parse(request.body));
  });

  app.post("/commands/generate_shopping_from_plan", sesion, async (request) => {
    return cocina.generarCompra(request.viewer, generarCompraSchema.parse(request.body));
  });
}
