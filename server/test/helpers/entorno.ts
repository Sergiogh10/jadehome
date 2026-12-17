import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { FastifyInstance } from "fastify";
import { buildApp } from "../../src/app.js";
import { createDb } from "../../src/db/client.js";
import { parseEnv } from "../../src/lib/env.js";
import { crearServicioAuth } from "../../src/services/auth-service.js";
import { URL_PRUEBAS } from "./global-setup.js";

export const CLIENT_KEY = "una-clave-de-prueba-de-32-caracteres!";
export const JWT_SECRET = "un-secreto-jwt-de-prueba-de-al-menos-32-caracteres";
export const COSTE = 2 ** 10; // scrypt barato: solo para tests
export const CABECERA = { "x-jh-client": CLIENT_KEY };
export const CLAVE = "una-contraseña-larga-123";

const TABLAS = [
  "activity_events", "sync_revocations", "sync_sequence", "tags", "stores", "products", "shopping_lists", "shopping_items", "pantry_locations", "pantry_items", "pantry_movements", "purchases", "rooms", "task_lists", "tasks", "task_completions", "pets", "pet_events", "pet_schedules", "recipes", "recipe_ingredients", "recipe_steps", "meal_slots", "meal_plan_entries", "fin_accounts", "fin_categories", "fin_transactions", "fin_recurring_rules", "fin_budgets", "fin_goals", "fin_goal_contributions", "fin_valuations", "subscriptions", "subscription_price_history", "fam_contributions", "fam_liabilities_meta", "fam_insurances", "fam_utilities", "wishes", "wish_images", "attachments", "gift_reservations", "plans", "plan_favorites", "plan_collections", "plan_collection_items", "country_visits", "patches", "achievement_unlocks", "dream_destinations", "dream_destination_prefs", "trips", "itinerary_items", "bookings", "packing_items", "trip_experiences", "entity_links",
  "refresh_tokens", "invitations", "family_members", "families", "users",
];

export interface Usuario {
  userId: string;
  email: string;
  token: string;
  refresh: string;
  auth: { authorization: string; "x-jh-client": string };
}

export function crearEntorno(opciones: { limiteAuth?: number } = {}) {
  const { db, pool, ping, close } = createDb(URL_PRUEBAS);
  const env = parseEnv({ NODE_ENV: "test", DATABASE_URL: URL_PRUEBAS, CLIENT_KEY, JWT_SECRET, FIELD_ENCRYPTION_KEY: "una-clave-de-cifrado-de-prueba-de-32+", FILES_DIR: mkdtempSync(join(tmpdir(), "jh-fotos-")) });
  const app: FastifyInstance = buildApp({ env, checkDb: ping, db, costeScrypt: COSTE, limiteAuthPorMinuto: opciones.limiteAuth ?? 100_000 });
  const servicio = crearServicioAuth({ db, jwtSecret: JWT_SECRET, costeScrypt: COSTE });

  async function limpiar(): Promise<void> {
    await pool.query("SET FOREIGN_KEY_CHECKS = 0");
    for (const t of TABLAS) await pool.query(`TRUNCATE TABLE \`${t}\``);
  }

  async function login(email: string, password = CLAVE, deviceName = "iPhone de prueba"): Promise<Usuario> {
    const res = await app.inject({ method: "POST", url: "/auth/login", headers: CABECERA, payload: { email, password, deviceName } });
    const t = res.json() as { accessToken: string; refreshToken: string };
    const me = await app.inject({ method: "GET", url: "/me", headers: { ...CABECERA, authorization: `Bearer ${t.accessToken}` } });
    return {
      userId: (me.json() as { userId: string }).userId,
      email,
      token: t.accessToken,
      refresh: t.refreshToken,
      auth: { ...CABECERA, authorization: `Bearer ${t.accessToken}` },
    };
  }

  /** Crea a Sergio (propietario) y a Helena (por invitación) y devuelve sus sesiones. */
  async function crearPareja(): Promise<{ sergio: Usuario; helena: Usuario; recoveryHelena: string; recoverySergio: string }> {
    const { recoveryCode: recoverySergio } = await servicio.crearPropietario({
      email: "sergio@example.com", password: CLAVE, displayName: "Sergio", familyName: "Casa de Sergio y Helena",
    });
    const sergio = await login("sergio@example.com");
    const inv = await app.inject({ method: "POST", url: "/family/invitations", headers: sergio.auth });
    const { code } = inv.json() as { code: string };
    const acc = await app.inject({
      method: "POST", url: "/auth/accept-invitation", headers: CABECERA,
      payload: { code, email: "helena@example.com", password: CLAVE, displayName: "Helena", deviceName: "iPhone de Helena" },
    });
    const { recoveryCode: recoveryHelena } = acc.json() as { recoveryCode: string };
    const helena = await login("helena@example.com");
    return { sergio, helena, recoveryHelena, recoverySergio };
  }

  /** Una familia ajena (una sola persona) para probar el aislamiento entre familias. */
  async function crearOtraFamilia(): Promise<Usuario> {
    const { hashClave } = await import("../../src/auth/password.js");
    const { uuidv7 } = await import("../../src/lib/uuid.js");
    const userId = uuidv7();
    const familyId = uuidv7();
    const hash = await hashClave(CLAVE, COSTE);
    await pool.query("INSERT INTO users (id, email, password_hash, display_name, created_at) VALUES (?, 'intrusa@example.com', ?, 'Intrusa', UTC_TIMESTAMP(3))", [userId, hash]);
    await pool.query("INSERT INTO families (id, name, created_by, created_at) VALUES (?, 'Otra casa', ?, UTC_TIMESTAMP(3))", [familyId, userId]);
    await pool.query("INSERT INTO family_members (family_id, user_id, role, color, joined_at) VALUES (?, ?, 'owner', '#000', UTC_TIMESTAMP(3))", [familyId, userId]);
    return login("intrusa@example.com");
  }

  return { app, db, pool, servicio, limpiar, login, crearPareja, crearOtraFamilia, cerrar: async () => { await app.close(); await close(); } };
}

export type Entorno = ReturnType<typeof crearEntorno>;
