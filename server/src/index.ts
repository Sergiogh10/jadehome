import { buildApp } from "./app.js";
import { createDb } from "./db/client.js";
import { aplicarMigraciones } from "./db/migrate.js";
import { parseEnv } from "./lib/env.js";

// Sin `await` al nivel superior: Hostinger (lsnode.js) carga este archivo con require().
async function main(): Promise<void> {
  let env;
  try {
    env = parseEnv(process.env);
  } catch (e) {
    console.error((e as Error).message);
    process.exit(1);
  }

  const { ping, close, pool, db } = createDb(env.DATABASE_URL);
  await aplicarMigraciones(pool);
  const app = buildApp({ env, checkDb: ping, db });

  const apagar = async () => {
    await app.close();
    await close();
    process.exit(0);
  };
  process.on("SIGTERM", apagar);
  process.on("SIGINT", apagar);

  // Hostinger inyecta PORT; en local es 3000.
  await app.listen({ port: env.PORT, host: "0.0.0.0" });
}

main().catch((e: unknown) => {
  console.error("No se pudo arrancar el servidor:", (e as Error).message);
  process.exit(1);
});
