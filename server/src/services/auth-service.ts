import { COSTE_SCRYPT, hashClave, verificarClave } from "../auth/password.js";
import {
  VIDA_ACCESS_SEGUNDOS,
  VIDA_REFRESH_MS,
  codigoInvitacion,
  codigoRecuperacion,
  firmarAccessToken,
  hashInvitacion,
  hashToken,
  normalizarCodigo,
  nuevoRefreshToken,
} from "../auth/tokens.js";
import type { Db, Ejecutor, Viewer } from "../db/types.js";
import { ErrorApi, noAutorizado, peticionNoValida } from "../lib/errors.js";
import { uuidv7 } from "../lib/uuid.js";
import * as repo from "../repos/auth-repo.js";

const MAX_FALLOS = 5;
const BLOQUEO_MS = 15 * 60 * 1000;
const VIDA_INVITACION_MS = 48 * 60 * 60 * 1000;
const MAX_MIEMBROS = 2;
const COLORES = { owner: "#3E8E6B", member: "#D9822B" } as const;

export interface TokenPair {
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
}

export interface Opciones {
  db: Db;
  jwtSecret: string;
  /** Coste de scrypt; los tests lo bajan para ir rápido. */
  costeScrypt?: number;
  ahora?: () => Date;
}

const email = (e: string) => e.trim().toLowerCase();
const bloqueada = () => new ErrorApi(423, "account_locked", "Demasiados intentos. Espera unos minutos y vuelve a probar.");
const credencialesNoValidas = () => new ErrorApi(401, "invalid_credentials", "Email o contraseña incorrectos.");

export function crearServicioAuth({ db, jwtSecret, costeScrypt = COSTE_SCRYPT, ahora = () => new Date() }: Opciones) {
  let falso: Promise<string> | undefined;
  /** Hash de relleno: mismo coste cuando el email no existe, para no delatar qué cuentas hay. */
  const hashFalso = () => (falso ??= hashClave("relleno-no-usar", costeScrypt));

  async function emitir(
    ex: Ejecutor,
    u: { userId: string; familyId: string },
    sesion: { sessionId: string; deviceName: string; createdAt: Date },
  ): Promise<TokenPair> {
    const ts = ahora();
    const refreshToken = nuevoRefreshToken();
    await repo.insertarRefresh(ex, {
      id: uuidv7(),
      sessionId: sesion.sessionId,
      userId: u.userId,
      deviceName: sesion.deviceName,
      tokenHash: hashToken(refreshToken),
      createdAt: sesion.createdAt,
      expiresAt: new Date(ts.getTime() + VIDA_REFRESH_MS),
      lastUsedAt: ts,
    });
    const accessToken = firmarAccessToken({ ...u, sessionId: sesion.sessionId }, jwtSecret, ts.getTime());
    return { accessToken, refreshToken, expiresIn: VIDA_ACCESS_SEGUNDOS };
  }

  async function familiaDe(ex: Ejecutor, userId: string): Promise<string> {
    const m = await repo.membresia(ex, userId);
    if (!m) throw noAutorizado();
    return m.familyId;
  }

  async function login(datos: { email: string; password: string; deviceName: string }): Promise<TokenPair> {
    const u = await repo.usuarioPorEmail(db, email(datos.email));
    if (!u) {
      await verificarClave(datos.password, await hashFalso());
      throw credencialesNoValidas();
    }
    const t = ahora();
    if (u.lockedUntil && u.lockedUntil > t) throw bloqueada();
    if (!(await verificarClave(datos.password, u.passwordHash))) {
      const bloquear = u.failedLogins + 1 >= MAX_FALLOS ? new Date(t.getTime() + BLOQUEO_MS) : null;
      await repo.registrarFallo(db, u.id, bloquear);
      throw credencialesNoValidas();
    }
    if (u.failedLogins > 0 || u.lockedUntil) await repo.reiniciarFallos(db, u.id);
    const familyId = await familiaDe(db, u.id);
    return emitir(db, { userId: u.id, familyId }, { sessionId: uuidv7(), deviceName: datos.deviceName, createdAt: t });
  }

  async function refrescar(token: string): Promise<TokenPair> {
    const t = ahora();
    const fila = await repo.refreshPorHash(db, hashToken(token));
    if (!fila) throw noAutorizado();
    if (fila.revokedAt) {
      // Token ya rotado reutilizado con la sesión aún viva: posible robo → se cierran todas las sesiones.
      if (await repo.sesionActiva(db, fila.sessionId, fila.userId, t)) await repo.revocarTodas(db, fila.userId, t);
      throw noAutorizado();
    }
    if (fila.expiresAt <= t) throw noAutorizado();
    return db.transaction(async (tx) => {
      if (!(await repo.revocarRefresh(tx, fila.id, t))) throw noAutorizado(); // carrera: otro refresco se adelantó
      const familyId = await familiaDe(tx, fila.userId);
      return emitir(
        tx,
        { userId: fila.userId, familyId },
        { sessionId: fila.sessionId, deviceName: fila.deviceName, createdAt: fila.createdAt },
      );
    });
  }

  async function cerrarSesionConToken(viewer: Viewer, sessionId: string, token: string): Promise<void> {
    const fila = await repo.refreshPorHash(db, hashToken(token));
    // Solo se puede cerrar la propia sesión con su propio token.
    if (!fila || fila.userId !== viewer.userId || fila.sessionId !== sessionId) throw noAutorizado();
    await repo.revocarSesion(db, viewer.userId, sessionId, ahora());
  }

  async function crearInvitacion(viewer: Viewer): Promise<{ code: string; expiresAt: Date }> {
    return db.transaction(async (tx) => {
      await repo.bloquearFamilia(tx, viewer.familyId);
      const miembros = await repo.miembrosDeFamilia(tx, viewer.familyId);
      if (miembros.length >= MAX_MIEMBROS) throw new ErrorApi(409, "family_full", "La familia ya está completa.");
      const t = ahora();
      await repo.caducarPendientes(tx, viewer.familyId, t);
      const code = codigoInvitacion();
      const expiresAt = new Date(t.getTime() + VIDA_INVITACION_MS);
      await repo.insertarInvitacion(tx, {
        id: uuidv7(),
        familyId: viewer.familyId,
        createdBy: viewer.userId,
        codeHash: hashInvitacion(code, jwtSecret),
        expiresAt,
      });
      return { code, expiresAt };
    });
  }

  async function aceptarInvitacion(datos: {
    code: string;
    email: string;
    password: string;
    displayName: string;
    deviceName: string;
  }): Promise<{ tokens: TokenPair; recoveryCode: string }> {
    const invalida = () => new ErrorApi(403, "invalid_invitation", "El código no es válido o ha caducado.");
    const codeHash = hashInvitacion(normalizarCodigo(datos.code), jwtSecret);
    // Comprobación barata antes del scrypt (que consume memoria y CPU).
    if (!(await repo.invitacionValida(db, codeHash, ahora()))) throw invalida();
    const correo = email(datos.email);
    if (await repo.usuarioPorEmail(db, correo)) {
      throw new ErrorApi(400, "email_in_use", "No se pudo crear la cuenta con esos datos.");
    }
    const recoveryCode = codigoRecuperacion();
    const [passwordHash, recoveryHash] = await Promise.all([
      hashClave(datos.password, costeScrypt),
      hashClave(recoveryCode, costeScrypt),
    ]);

    const tokens = await db.transaction(async (tx) => {
      const t = ahora();
      const inv = await repo.invitacionValida(tx, codeHash, t);
      if (!inv) throw invalida();
      await repo.bloquearFamilia(tx, inv.familyId);
      if ((await repo.miembrosDeFamilia(tx, inv.familyId)).length >= MAX_MIEMBROS) {
        throw new ErrorApi(403, "family_full", "La familia ya está completa.");
      }
      const userId = uuidv7();
      await repo.insertarUsuario(tx, {
        id: userId,
        email: correo,
        passwordHash,
        recoveryCodeHash: recoveryHash,
        displayName: datos.displayName.trim(),
        createdAt: t,
      });
      if (!(await repo.reclamarInvitacion(tx, inv.id, userId, t))) throw invalida();
      await repo.insertarMiembro(tx, {
        familyId: inv.familyId,
        userId,
        role: "member",
        color: COLORES.member,
        joinedAt: t,
      });
      return emitir(tx, { userId, familyId: inv.familyId }, { sessionId: uuidv7(), deviceName: datos.deviceName, createdAt: t });
    });
    return { tokens, recoveryCode };
  }

  async function recuperar(datos: { email: string; recoveryCode: string; newPassword: string }): Promise<string> {
    const u = await repo.usuarioPorEmail(db, email(datos.email));
    if (!u || !u.recoveryCodeHash) {
      await verificarClave(datos.recoveryCode, await hashFalso());
      throw credencialesNoValidas();
    }
    const t = ahora();
    if (u.lockedUntil && u.lockedUntil > t) throw bloqueada();
    if (!(await verificarClave(normalizarCodigo(datos.recoveryCode), u.recoveryCodeHash))) {
      const bloquear = u.failedLogins + 1 >= MAX_FALLOS ? new Date(t.getTime() + BLOQUEO_MS) : null;
      await repo.registrarFallo(db, u.id, bloquear);
      throw credencialesNoValidas();
    }
    const nuevoCodigo = codigoRecuperacion();
    const [passwordHash, recoveryHash] = await Promise.all([
      hashClave(datos.newPassword, costeScrypt),
      hashClave(nuevoCodigo, costeScrypt),
    ]);
    await db.transaction(async (tx) => {
      await repo.actualizarClaves(tx, u.id, passwordHash, recoveryHash);
      await repo.revocarTodas(tx, u.id, t);
    });
    return nuevoCodigo;
  }

  async function yo(viewer: Viewer) {
    const u = await repo.usuarioPorId(db, viewer.userId);
    if (!u) throw noAutorizado();
    const [nombreFamilia, miembros] = await Promise.all([
      repo.nombreFamilia(db, viewer.familyId),
      repo.miembrosDeFamilia(db, viewer.familyId),
    ]);
    return {
      userId: u.id,
      email: u.email,
      displayName: u.displayName,
      familyId: viewer.familyId,
      familyName: nombreFamilia ?? "",
      members: miembros,
    };
  }

  async function cambiarNombre(viewer: Viewer, displayName: string) {
    const nombre = displayName.trim();
    if (nombre.length === 0) throw peticionNoValida("El nombre no puede estar vacío.");
    await repo.actualizarNombre(db, viewer.userId, nombre);
    return yo(viewer);
  }

  async function sesiones(viewer: Viewer, sessionActual: string) {
    const filas = await repo.sesionesActivas(db, viewer.userId, ahora());
    return filas.map((f) => ({
      id: f.sessionId,
      deviceName: f.deviceName,
      createdAt: f.createdAt,
      lastUsedAt: f.lastUsedAt,
      current: f.sessionId === sessionActual,
    }));
  }

  async function cerrarSesion(viewer: Viewer, sessionId: string): Promise<void> {
    const n = await repo.revocarSesion(db, viewer.userId, sessionId, ahora());
    if (n === 0) throw new ErrorApi(404, "not_found", "No encontrado.");
  }

  /** ¿La sesión del token sigue abierta? (cerrar una sesión invalida su access token al instante). */
  const sesionVigente = (viewer: Viewer, sessionId: string) =>
    repo.sesionActiva(db, sessionId, viewer.userId, ahora());

  /** Alta de la primera cuenta (`npm run create-owner`). Solo si no hay ninguna. */
  async function crearPropietario(datos: {
    email: string;
    password: string;
    displayName: string;
    familyName: string;
  }): Promise<{ recoveryCode: string }> {
    if (datos.password.length < 12) throw peticionNoValida("La contraseña debe tener al menos 12 caracteres.");
    const recoveryCode = codigoRecuperacion();
    const [passwordHash, recoveryHash] = await Promise.all([
      hashClave(datos.password, costeScrypt),
      hashClave(recoveryCode, costeScrypt),
    ]);
    await db.transaction(async (tx) => {
      if (await repo.hayUsuarios(tx)) throw new ErrorApi(409, "owner_exists", "Ya existe una cuenta propietaria.");
      const t = ahora();
      const userId = uuidv7();
      const familyId = uuidv7();
      await repo.insertarUsuario(tx, {
        id: userId,
        email: email(datos.email),
        passwordHash,
        recoveryCodeHash: recoveryHash,
        displayName: datos.displayName.trim(),
        createdAt: t,
      });
      await repo.insertarFamilia(tx, { id: familyId, name: datos.familyName.trim(), createdBy: userId, createdAt: t });
      await repo.insertarMiembro(tx, { familyId, userId, role: "owner", color: COLORES.owner, joinedAt: t });
    });
    return { recoveryCode };
  }

  return {
    login,
    refrescar,
    cerrarSesionConToken,
    crearInvitacion,
    aceptarInvitacion,
    recuperar,
    yo,
    cambiarNombre,
    sesiones,
    cerrarSesion,
    sesionVigente,
    crearPropietario,
  };
}

export type ServicioAuth = ReturnType<typeof crearServicioAuth>;
