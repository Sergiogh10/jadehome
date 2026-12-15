import type { FastifyInstance } from "fastify";

interface Opciones {
  checkDb: () => Promise<boolean>;
}

export function registrarHealth(app: FastifyInstance, { checkDb }: Opciones): void {
  app.get("/health", async (request) => {
    // `autorizado` lo calcula el hook de cliente; sin cabecera no se revela nada de MySQL.
    if (!request.clienteAutorizado) return { status: "ok" as const };
    const up = await checkDb().catch(() => false);
    return { status: "ok" as const, db: up ? ("up" as const) : ("down" as const) };
  });
}
