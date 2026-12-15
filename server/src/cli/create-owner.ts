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
const rl = createInterface({ input: process.stdin, output: salida, terminal: true });

function preguntar(texto: string, secreto = false): Promise<string> {
  return new Promise((resolver) => {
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

  const email = await preguntar("Email de la cuenta propietaria: ");
  const displayName = await preguntar("Nombre que se mostrará (p. ej. Sergio): ");
  const familyName = (await preguntar("Nombre de la familia [Casa de Sergio y Helena]: ")) || "Casa de Sergio y Helena";
  const password = await preguntar("Contraseña (mínimo 12 caracteres, no se muestra): ", true);
  const repetida = await preguntar("Repite la contraseña: ", true);
  if (password !== repetida) throw new Error("Las contraseñas no coinciden.");
  rl.close();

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
