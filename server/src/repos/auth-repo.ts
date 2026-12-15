import { and, eq, gt, isNull, sql } from "drizzle-orm";
import type { Ejecutor } from "../db/types.js";
import { families, familyMembers, invitations, refreshTokens, users } from "../db/schema.js";

// Repositorio de autenticación: único sitio, junto con el de sync, que habla con las tablas de cuentas.

export type Usuario = typeof users.$inferSelect;
export type Refresh = typeof refreshTokens.$inferSelect;

export async function usuarioPorEmail(ex: Ejecutor, email: string): Promise<Usuario | undefined> {
  const [u] = await ex.select().from(users).where(eq(users.email, email)).limit(1);
  return u;
}

export async function hayUsuarios(ex: Ejecutor): Promise<boolean> {
  const [u] = await ex.select({ id: users.id }).from(users).limit(1);
  return u !== undefined;
}

export async function usuarioPorId(ex: Ejecutor, id: string): Promise<Usuario | undefined> {
  const [u] = await ex.select().from(users).where(eq(users.id, id)).limit(1);
  return u;
}

/** Suma un fallo; si se pasa `bloquearHasta`, bloquea la cuenta y reinicia el contador del siguiente ciclo. */
export async function registrarFallo(ex: Ejecutor, id: string, bloquearHasta: Date | null): Promise<void> {
  await ex
    .update(users)
    .set(
      bloquearHasta
        ? { failedLogins: 0, lockedUntil: bloquearHasta }
        : { failedLogins: sql`${users.failedLogins} + 1` },
    )
    .where(eq(users.id, id));
}

/** Tras un bloqueo, el contador vuelve a cero para que el siguiente ciclo cuente 5 intentos otra vez. */
export async function reiniciarFallos(ex: Ejecutor, id: string): Promise<void> {
  await ex.update(users).set({ failedLogins: 0, lockedUntil: null }).where(eq(users.id, id));
}

export async function insertarUsuario(ex: Ejecutor, u: typeof users.$inferInsert): Promise<void> {
  await ex.insert(users).values(u);
}

export async function actualizarClaves(
  ex: Ejecutor,
  id: string,
  passwordHash: string,
  recoveryCodeHash: string,
): Promise<void> {
  await ex
    .update(users)
    .set({ passwordHash, recoveryCodeHash, failedLogins: 0, lockedUntil: null })
    .where(eq(users.id, id));
}

export async function actualizarNombre(ex: Ejecutor, id: string, displayName: string): Promise<void> {
  await ex.update(users).set({ displayName }).where(eq(users.id, id));
}

export async function insertarFamilia(ex: Ejecutor, f: typeof families.$inferInsert): Promise<void> {
  await ex.insert(families).values(f);
}

export async function nombreFamilia(ex: Ejecutor, id: string): Promise<string | undefined> {
  const [f] = await ex.select({ name: families.name }).from(families).where(eq(families.id, id)).limit(1);
  return f?.name;
}

export async function insertarMiembro(ex: Ejecutor, m: typeof familyMembers.$inferInsert): Promise<void> {
  await ex.insert(familyMembers).values(m);
}

export async function membresia(ex: Ejecutor, userId: string) {
  const [m] = await ex.select().from(familyMembers).where(eq(familyMembers.userId, userId)).limit(1);
  return m;
}

export async function miembrosDeFamilia(ex: Ejecutor, familyId: string) {
  return ex
    .select({
      userId: familyMembers.userId,
      role: familyMembers.role,
      color: familyMembers.color,
      displayName: users.displayName,
    })
    .from(familyMembers)
    .innerJoin(users, eq(users.id, familyMembers.userId))
    .where(eq(familyMembers.familyId, familyId))
    .orderBy(familyMembers.joinedAt);
}

/** Bloquea la fila de la familia: serializa altas de miembros e invitaciones. */
export async function bloquearFamilia(ex: Ejecutor, familyId: string): Promise<void> {
  await ex.select({ id: families.id }).from(families).where(eq(families.id, familyId)).for("update");
}

export async function insertarInvitacion(ex: Ejecutor, i: typeof invitations.$inferInsert): Promise<void> {
  await ex.insert(invitations).values(i);
}

/** Caduca las invitaciones sin usar de la familia (solo hay una vigente a la vez). */
export async function caducarPendientes(ex: Ejecutor, familyId: string, ahora: Date): Promise<void> {
  await ex
    .update(invitations)
    .set({ expiresAt: ahora })
    .where(and(eq(invitations.familyId, familyId), isNull(invitations.usedAt), gt(invitations.expiresAt, ahora)));
}

export async function invitacionValida(ex: Ejecutor, codeHash: string, ahora: Date) {
  const [i] = await ex
    .select()
    .from(invitations)
    .where(and(eq(invitations.codeHash, codeHash), isNull(invitations.usedAt), gt(invitations.expiresAt, ahora)))
    .limit(1);
  return i;
}

/** Marca la invitación como usada. `false` si otro proceso se adelantó. */
export async function reclamarInvitacion(ex: Ejecutor, id: string, userId: string, ahora: Date): Promise<boolean> {
  const [res] = await ex
    .update(invitations)
    .set({ usedBy: userId, usedAt: ahora })
    .where(and(eq(invitations.id, id), isNull(invitations.usedAt)));
  return res.affectedRows === 1;
}

export async function insertarRefresh(ex: Ejecutor, r: typeof refreshTokens.$inferInsert): Promise<void> {
  await ex.insert(refreshTokens).values(r);
}

export async function refreshPorHash(ex: Ejecutor, tokenHash: string): Promise<Refresh | undefined> {
  const [r] = await ex.select().from(refreshTokens).where(eq(refreshTokens.tokenHash, tokenHash)).limit(1);
  return r;
}

export async function revocarRefresh(ex: Ejecutor, id: string, ahora: Date): Promise<boolean> {
  const [res] = await ex
    .update(refreshTokens)
    .set({ revokedAt: ahora })
    .where(and(eq(refreshTokens.id, id), isNull(refreshTokens.revokedAt)));
  return res.affectedRows === 1;
}

export async function revocarSesion(ex: Ejecutor, userId: string, sessionId: string, ahora: Date): Promise<number> {
  const [res] = await ex
    .update(refreshTokens)
    .set({ revokedAt: ahora })
    .where(
      and(eq(refreshTokens.userId, userId), eq(refreshTokens.sessionId, sessionId), isNull(refreshTokens.revokedAt)),
    );
  return res.affectedRows;
}

export async function revocarTodas(ex: Ejecutor, userId: string, ahora: Date): Promise<void> {
  await ex
    .update(refreshTokens)
    .set({ revokedAt: ahora })
    .where(and(eq(refreshTokens.userId, userId), isNull(refreshTokens.revokedAt)));
}

export async function sesionesActivas(ex: Ejecutor, userId: string, ahora: Date) {
  return ex
    .select()
    .from(refreshTokens)
    .where(and(eq(refreshTokens.userId, userId), isNull(refreshTokens.revokedAt), gt(refreshTokens.expiresAt, ahora)))
    .orderBy(refreshTokens.createdAt);
}

export async function sesionActiva(ex: Ejecutor, sessionId: string, userId: string, ahora: Date): Promise<boolean> {
  const [r] = await ex
    .select({ id: refreshTokens.id })
    .from(refreshTokens)
    .where(
      and(
        eq(refreshTokens.sessionId, sessionId),
        eq(refreshTokens.userId, userId),
        isNull(refreshTokens.revokedAt),
        gt(refreshTokens.expiresAt, ahora),
      ),
    )
    .limit(1);
  return r !== undefined;
}
