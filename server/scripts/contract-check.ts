import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { parse } from "yaml";
import { buildApp } from "../src/app.js";
import { createDb } from "../src/db/client.js";
import { parseEnv } from "../src/lib/env.js";

// Rutas técnicas que no forman parte del contrato.
const FUERA_DE_CONTRATO = new Set(["GET /robots.txt"]);

const ruta = fileURLToPath(new URL("../../contract/openapi.yaml", import.meta.url));
const doc = parse(readFileSync(ruta, "utf8")) as { paths?: Record<string, Record<string, unknown>> };

const delContrato = new Set<string>();
for (const [path, metodos] of Object.entries(doc.paths ?? {})) {
  for (const metodo of Object.keys(metodos)) {
    if (["get", "post", "put", "patch", "delete"].includes(metodo)) {
      delContrato.add(`${metodo.toUpperCase()} ${path.replace(/\{(\w+)\}/g, ":$1")}`);
    }
  }
}

const implementadas = new Set<string>();
const { db, close } = createDb("mysql://x:x@127.0.0.1:3306/x"); // el pool no conecta hasta la primera consulta
const app = buildApp({
  env: parseEnv({
    NODE_ENV: "test",
    DATABASE_URL: "mysql://x:x@127.0.0.1:3306/x",
    CLIENT_KEY: "x".repeat(32),
    JWT_SECRET: "y".repeat(32),
  }),
  checkDb: async () => true,
  db,
  onRoute: (metodo, url) => {
    if (metodo !== "HEAD" && metodo !== "OPTIONS") implementadas.add(`${metodo} ${url}`);
  },
});
await app.ready();
await app.close();
await close();

const sinImplementar = [...delContrato].filter((r) => !implementadas.has(r));
const sinContrato = [...implementadas].filter((r) => !delContrato.has(r) && !FUERA_DE_CONTRATO.has(r));

if (sinImplementar.length || sinContrato.length) {
  for (const r of sinImplementar) console.error(`En el contrato pero sin implementar: ${r}`);
  for (const r of sinContrato) console.error(`Implementada pero fuera del contrato: ${r}`);
  process.exit(1);
}
console.log(`Contrato OK (${delContrato.size} operaciones).`);
