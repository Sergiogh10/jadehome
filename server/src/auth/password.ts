import { randomBytes, scrypt, timingSafeEqual } from "node:crypto";

/** Coste por defecto de docs/PRIVACY.md §6: N = 2^17, r = 8, p = 1. */
export const COSTE_SCRYPT = 2 ** 17;
const R = 8;
const P = 1;
const LONGITUD = 64;
const MAXMEM = 256 * 1024 * 1024;

function derivar(clave: string, sal: Buffer, n: number, r: number, p: number): Promise<Buffer> {
  return new Promise((resolver, rechazar) => {
    scrypt(clave.normalize("NFKC"), sal, LONGITUD, { N: n, r, p, maxmem: MAXMEM }, (err, key) =>
      err ? rechazar(err) : resolver(key),
    );
  });
}

/** Formato: `scrypt$N$r$p$sal(base64)$hash(base64)`. */
export async function hashClave(clave: string, n: number = COSTE_SCRYPT): Promise<string> {
  const sal = randomBytes(16);
  const hash = await derivar(clave, sal, n, R, P);
  return `scrypt$${n}$${R}$${P}$${sal.toString("base64")}$${hash.toString("base64")}`;
}

export async function verificarClave(clave: string, guardado: string): Promise<boolean> {
  const partes = guardado.split("$");
  if (partes.length !== 6 || partes[0] !== "scrypt") return false;
  const [, n, r, p, sal, hash] = partes as [string, string, string, string, string, string];
  const esperado = Buffer.from(hash, "base64");
  const obtenido = await derivar(clave, Buffer.from(sal, "base64"), Number(n), Number(r), Number(p));
  return esperado.length === obtenido.length && timingSafeEqual(esperado, obtenido);
}
