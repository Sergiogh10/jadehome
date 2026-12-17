import { createCipheriv, createDecipheriv, createHash, randomBytes } from "node:crypto";
import { peticionNoValida } from "./errors.js";

// Cifrado de campos `_enc` (docs/PRIVACY.md §8): AES-256-GCM. Formato: iv (12) + etiqueta (16) + texto cifrado.
let clave: Buffer | null = null;

export function configurarCifrado(secreto: string | undefined): void {
  clave = secreto ? createHash("sha256").update(secreto).digest() : null;
}

/** Sin clave no se guarda nada en claro: la petición se rechaza. */
export function cifrar(texto: string): Buffer {
  if (!clave) throw peticionNoValida("El servidor no tiene configurado el cifrado.");
  const iv = randomBytes(12);
  const c = createCipheriv("aes-256-gcm", clave, iv);
  const datos = Buffer.concat([c.update(texto, "utf8"), c.final()]);
  return Buffer.concat([iv, c.getAuthTag(), datos]);
}

export function descifrar(valor: Buffer | null | undefined): string | null {
  if (!valor || !clave) return null;
  const d = createDecipheriv("aes-256-gcm", clave, valor.subarray(0, 12));
  d.setAuthTag(valor.subarray(12, 28));
  return Buffer.concat([d.update(valor.subarray(28)), d.final()]).toString("utf8");
}
