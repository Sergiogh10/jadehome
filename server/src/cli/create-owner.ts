import { Writable } from "node:stream";
import { createInterface } from "node:readline";
import { createDb } from "../db/client.js";
import { aplicarMigraciones } from "../db/migrate.js";
import { ErrorApi } from "../lib/errors.js";
import { crearServicioAuth } from "../services/auth-service.js";

// `npm run create-owner`: crea la primera cuenta (Sergio) y la familia. El registro está cerrado,
// así que esta es la única forma de tener un propietario. Los datos se piden por teclado: nada por chat.

let oculto = false;
const salida = new Writable({
  write(chunk: Buffer, _enc, cb) {
    if (!oculto) process.stdout.write(chunk);
    cb();
  },
});
let rlInterno: ReturnType<typeof createInterface> | undefined;
function lector(): ReturnType<typeof createInterface> {
  rlInterno ??= createInterface({ input: process.stdin, output: salida, terminal: true });
  return rlInterno;
}

/** Valor de una variable de entorno (se usa `read -rs` en el shell para no dejar secretos en el historial). */
function entorno(nombre: string): string {
  return (process.env[nombre] ?? "").trim();
}

function preguntar(texto: string, secreto = false): Promise<string> {
  return new Promise((resolver) => {
    const rl = lector();
    process.stdout.write(texto);
    oculto = secreto;
    rl.question("", (respuesta) => {
      oculto = false;
      if (secreto) process.stdout.write("\n");
      resolver(respuesta.trim());
    });
  });
}

async function main(): Promise<void> {
  let url = process.env["DATABASE_URL"] ?? "";
  if (!url) url = await preguntar("DATABASE_URL (no se muestra): ", true);
  if (!url.startsWith("mysql://")) throw new Error("DATABASE_URL debe empezar por mysql://");

  // Alternativa sin prompts: JH_OWNER_EMAIL, JH_OWNER_NAME, JH_FAMILY_NAME y JH_OWNER_PASSWORD.
  const email = entorno("JH_OWNER_EMAIL") || (await preguntar("Email de la cuenta propietaria: "));
  const displayName = entorno("JH_OWNER_NAME") || (await preguntar("Nombre que se mostrará (p. ej. Sergio): "));
  const familyName =
    entorno("JH_FAMILY_NAME") ||
    (await preguntar("Nombre de la familia [Casa de Sergio y Helena]: ")) ||
    "Casa de Sergio y Helena";
  let password = entorno("JH_OWNER_PASSWORD");
  if (!password) {
    password = await preguntar("Contraseña (mínimo 12 caracteres, no se muestra): ", true);
    const repetida = await preguntar("Repite la contraseña: ", true);
    if (password !== repetida) throw new Error("Las contraseñas no coinciden.");
  }
  rlInterno?.close();

  const { pool, db, close } = createDb(url);
  try {
    await aplicarMigraciones(pool);
    // JWT_SECRET no interviene al crear la cuenta; el valor es solo para construir el servicio.
    const auth = crearServicioAuth({ db, jwtSecret: process.env["JWT_SECRET"] ?? "x".repeat(32) });
    const { recoveryCode } = await auth.crearPropietario({ email, password, displayName, familyName });
    console.log("\nCuenta creada.\n");
    console.log("CÓDIGO DE RECUPERACIÓN (se muestra solo esta vez; guárdalo en tu gestor de contraseñas):\n");
    console.log(`    ${recoveryCode}\n`);
  } finally {
    await close();
  }
}

main().catch((e: unknown) => {
  console.error(e instanceof ErrorApi ? e.message : `Error: ${(e as Error).message}`);
  process.exit(1);
});
