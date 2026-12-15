import { buildApp } from "./app.js";
import { createDb } from "./db/client.js";
import { parseEnv } from "./lib/env.js";

let env;
try {
  env = parseEnv(process.env);
} catch (e) {
  console.error((e as Error).message);
  process.exit(1);
}

const { ping, close } = createDb(env.DATABASE_URL);
const app = buildApp({ env, checkDb: ping });

const apagar = async () => {
  await app.close();
  await close();
  process.exit(0);
};
process.on("SIGTERM", apagar);
process.on("SIGINT", apagar);

// Hostinger inyecta PORT; en local es 3000.
await app.listen({ port: env.PORT, host: "0.0.0.0" });
