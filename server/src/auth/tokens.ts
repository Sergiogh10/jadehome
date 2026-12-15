import { createHash, createHmac, randomBytes, randomInt, timingSafeEqual } from "node:crypto";

export const VIDA_ACCESS_SEGUNDOS = 15 * 60;
export const VIDA_REFRESH_MS = 30 * 24 * 60 * 60 * 1000;

export interface Claims {
  sub: string; // userId
  fam: string; // familyId
  sid: string; // sessionId
  iat: number;
  exp: number;
}

const b64 = (x: Buffer | string) => Buffer.from(x).toString("base64url");
const CABECERA = b64(JSON.stringify({ alg: "HS256", typ: "JWT" }));

function firmar(datos: string, secreto: string): Buffer {
  return createHmac("sha256", secreto).update(datos).digest();
}

/** JWT HS256 con `node:crypto` (sin librerías nativas). */
export function firmarAccessToken(
  datos: { userId: string; familyId: string; sessionId: string },
  secreto: string,
  ahora: number = Date.now(),
): string {
  const iat = Math.floor(ahora / 1000);
  const claims: Claims = { sub: datos.userId, fam: datos.familyId, sid: datos.sessionId, iat, exp: iat + VIDA_ACCESS_SEGUNDOS };
  const cuerpo = `${CABECERA}.${b64(JSON.stringify(claims))}`;
  return `${cuerpo}.${b64(firmar(cuerpo, secreto))}`;
}

/** Devuelve los claims si la firma y la caducidad son válidas; si no, `null`. */
export function verificarAccessToken(token: string, secreto: string, ahora: number = Date.now()): Claims | null {
  const partes = token.split(".");
  if (partes.length !== 3) return null;
  const [cabecera, cuerpo, firma] = partes as [string, string, string];
  if (cabecera !== CABECERA) return null; // solo HS256: rechaza `none` y otros algoritmos
  const esperada = firmar(`${cabecera}.${cuerpo}`, secreto);
  const recibida = Buffer.from(firma, "base64url");
  if (recibida.length !== esperada.length || !timingSafeEqual(recibida, esperada)) return null;
  try {
    const c = JSON.parse(Buffer.from(cuerpo, "base64url").toString("utf8")) as Partial<Claims>;
    if (typeof c.sub !== "string" || typeof c.fam !== "string" || typeof c.sid !== "string") return null;
    if (typeof c.exp !== "number" || c.exp * 1000 <= ahora) return null;
    return c as Claims;
  } catch {
    return null;
  }
}

/** Refresh token opaco de 32 bytes. En base de datos solo se guarda su hash. */
export function nuevoRefreshToken(): string {
  return randomBytes(32).toString("base64url");
}

export function hashToken(token: string): string {
  return createHash("sha256").update(token).digest("hex");
}

// Alfabeto sin caracteres ambiguos (0/O, 1/I/L).
const ALFABETO = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";

function codigoAleatorio(longitud: number): string {
  let s = "";
  for (let i = 0; i < longitud; i++) s += ALFABETO[randomInt(ALFABETO.length)];
  return s;
}

export const codigoInvitacion = () => codigoAleatorio(8);
export const codigoRecuperacion = () => codigoAleatorio(24);

export function normalizarCodigo(codigo: string): string {
  return codigo.toUpperCase().replace(/[\s-]/g, "");
}

/** Hash con clave de servidor para códigos de invitación (cortos, de un solo uso). */
export function hashInvitacion(codigo: string, secreto: string): string {
  return createHmac("sha256", secreto).update(`inv:${normalizarCodigo(codigo)}`).digest("hex");
}
