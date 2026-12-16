import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

type Scope = "personal" | "family";
interface Cambio { entity: "tags"; id: string; op: "upsert" | "delete"; baseVersion: number; data?: { name: string; color: string; scope: Scope } }
interface Pull {
  changes: Array<{ id: string; version: number; serverSeq: number; ownerId: string; deletedAt: string | null; data: { name: string; scope: Scope } }>;
  activity: Array<{ summary: string; actorId: string; entityId: string }>;
  revoked: Array<{ entity: string; id: string }>;
  next: number;
  hasMore: boolean;
}

const crear = (id: string, name: string, scope: Scope): Cambio => ({ entity: "tags", id, op: "upsert", baseVersion: 0, data: { name, color: "#3E8E6B", scope } });
const editar = (id: string, baseVersion: number, name: string, scope: Scope): Cambio => ({ entity: "tags", id, op: "upsert", baseVersion, data: { name, color: "#3E8E6B", scope } });
const borrar = (id: string, baseVersion: number): Cambio => ({ entity: "tags", id, op: "delete", baseVersion });

const push = (u: Usuario, changes: unknown[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
async function pull(u: Usuario, since = 0, limit = 500): Promise<Pull> {
  const res = await e.app.inject({ method: "GET", url: `/sync/pull?since=${since}&limit=${limit}`, headers: u.auth });
  expect(res.statusCode).toBe(200);
  return res.json() as Pull;
}
const nombres = (p: Pull) => p.changes.map((c) => c.data.name).sort();

describe("sync: lo básico", () => {
  it("crear en un iPhone aparece en el otro (familiar) y devuelve versión y server_seq", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    const res = await push(sergio, [crear(id, "Cocina", "family")]);
    expect(res.statusCode).toBe(200);
    const { applied } = res.json() as { applied: Array<{ id: string; version: number; serverSeq: number }> };
    expect(applied[0]).toMatchObject({ id, version: 1 });
    expect(applied[0]?.serverSeq).toBeGreaterThan(0);
    const p = await pull(helena);
    expect(p.changes).toHaveLength(1);
    expect(p.changes[0]).toMatchObject({ id, version: 1, ownerId: sergio.userId, data: { name: "Cocina", scope: "family" } });
  });

  it("editar sube la versión; el pull con cursor solo trae lo nuevo", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [crear(id, "Cocina", "family")]);
    const primero = await pull(helena);
    await push(helena, [editar(id, 1, "Cocina grande", "family")]);
    const segundo = await pull(helena, primero.next);
    expect(segundo.changes).toHaveLength(1);
    expect(segundo.changes[0]).toMatchObject({ version: 2, data: { name: "Cocina grande" } });
    expect((await pull(helena, segundo.next)).changes).toHaveLength(0);
  });

  it("borrar deja una lápida (deletedAt) que recibe el otro", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [crear(id, "Vieja", "family")]);
    const antes = await pull(helena);
    await push(sergio, [borrar(id, 1)]);
    const p = await pull(helena, antes.next);
    expect(p.changes[0]?.deletedAt).not.toBeNull();
    expect(p.changes[0]?.version).toBe(2);
  });

  it("un conflicto de versión devuelve la copia del servidor y no pisa nada", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [crear(id, "Original", "family")]);
    await push(sergio, [editar(id, 1, "Cambio de Sergio", "family")]);
    const res = await push(helena, [editar(id, 1, "Cambio de Helena", "family")]);
    const cuerpo = res.json() as { applied: unknown[]; conflicts: Array<{ id: string; server: { version: number; data: { name: string } } }> };
    expect(cuerpo.applied).toHaveLength(0);
    expect(cuerpo.conflicts[0]?.server).toMatchObject({ version: 2, data: { name: "Cambio de Sergio" } });
    expect((await pull(sergio)).changes[0]?.data.name).toBe("Cambio de Sergio");
  });

  it("repetir el mismo push es idempotente al borrar y no duplica al crear", async () => {
    const { sergio } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [crear(id, "A", "family")]);
    const otra = await push(sergio, [crear(id, "A", "family")]);
    expect((otra.json() as { conflicts: unknown[] }).conflicts).toHaveLength(1);
    expect(await pull(sergio).then((p) => p.changes)).toHaveLength(1);
    await push(sergio, [borrar(id, 1)]);
    const dos = await push(sergio, [borrar(id, 1)]);
    expect(dos.statusCode).toBe(200);
  });

  it("pagina con limit y no pierde ni repite registros", async () => {
    const { sergio, helena } = await e.crearPareja();
    await push(sergio, ["a", "b", "c", "d", "e"].map((n) => crear(uuidv7(), n, "family")));
    const vistos: string[] = [];
    let cursor = 0;
    let vueltas = 0;
    for (;;) {
      const p = await pull(helena, cursor, 2);
      vistos.push(...p.changes.map((c) => c.data.name));
      cursor = p.next;
      vueltas++;
      if (!p.hasMore) break;
    }
    expect(vueltas).toBeGreaterThan(1);
    // 5 etiquetas + 5 eventos de actividad se reparten entre páginas sin perder ninguna etiqueta.
    expect(vistos.sort()).toEqual(["a", "b", "c", "d", "e"]);
  });

  it("valida la entrada: sin data en upsert, ámbito raro o ids que no son UUID dan 400", async () => {
    const { sergio } = await e.crearPareja();
    expect((await push(sergio, [{ entity: "tags", id: uuidv7(), op: "upsert", baseVersion: 0 }])).statusCode).toBe(400);
    expect((await push(sergio, [crear(uuidv7(), "x", "publico" as Scope)])).statusCode).toBe(400);
    expect((await push(sergio, [crear("no-uuid", "x", "family")])).statusCode).toBe(400);
    expect((await push(sergio, [crear(uuidv7(), "", "family")])).statusCode).toBe(400);
  });

  it("un tipo de registro desconocido da 400 y no escribe nada del resto del lote", async () => {
    const { sergio } = await e.crearPareja();
    const id = uuidv7();
    const res = await push(sergio, [crear(id, "Valida", "family"), { entity: "inventada", id: uuidv7(), op: "upsert", baseVersion: 0, data: { a: 1 } }]);
    expect(res.statusCode).toBe(400);
    expect((await pull(sergio)).changes).toHaveLength(0);
  });
});

describe("privacidad (docs/PRIVACY.md §3): tags", () => {
  it("Helena no recibe en /sync/pull los registros personales de Sergio, y viceversa", async () => {
    const { sergio, helena } = await e.crearPareja();
    await push(sergio, [crear(uuidv7(), "Secreto de Sergio", "personal"), crear(uuidv7(), "Común", "family")]);
    await push(helena, [crear(uuidv7(), "Secreto de Helena", "personal")]);
    expect(nombres(await pull(helena))).toEqual(["Común", "Secreto de Helena"]);
    expect(nombres(await pull(sergio))).toEqual(["Común", "Secreto de Sergio"]);
  });

  it("un push de Helena sobre un registro personal de Sergio devuelve 403 y no cambia nada (todo o nada)", async () => {
    const { sergio, helena } = await e.crearPareja();
    const suyo = uuidv7();
    await push(sergio, [crear(suyo, "Privado", "personal")]);
    const mio = uuidv7();
    for (const cambio of [editar(suyo, 1, "Hackeado", "personal"), borrar(suyo, 1), editar(suyo, 1, "Robado", "family")]) {
      const res = await push(helena, [crear(mio, "De Helena", "family"), cambio]);
      expect(res.statusCode).toBe(403);
    }
    expect(nombres(await pull(helena))).toEqual([]); // ni siquiera se aplicó la creación del mismo lote
    const p = await pull(sergio);
    expect(p.changes).toHaveLength(1);
    expect(p.changes[0]).toMatchObject({ version: 1, data: { name: "Privado", scope: "personal" } });
  });

  it("el 403 sobre un id ajeno no se distingue de otros 403 (no confirma contenido)", async () => {
    const { sergio, helena } = await e.crearPareja();
    const suyo = uuidv7();
    await push(sergio, [crear(suyo, "Privado", "personal")]);
    const res = await push(helena, [editar(suyo, 1, "x", "personal")]);
    expect(res.json()).toEqual({ error: { code: "forbidden", message: "No tienes permiso para hacer esto." } });
  });

  it("owner_id y family_id que envía el cliente se ignoran: se toman del token", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    const res = await push(helena, [
      { ...crear(id, "Mío", "family"), ownerId: sergio.userId, familyId: "00000000-0000-7000-8000-000000000000", data: { name: "Mío", color: "#fff", scope: "family", ownerId: sergio.userId } },
    ]);
    expect(res.statusCode).toBe(200);
    const p = await pull(sergio);
    expect(p.changes[0]?.ownerId).toBe(helena.userId);
  });

  it("solo el dueño puede cambiar el ámbito de un registro", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [crear(id, "Común", "family")]);
    expect((await push(helena, [editar(id, 1, "Común", "personal")])).statusCode).toBe(403);
    expect((await push(helena, [editar(id, 1, "Renombrado por Helena", "family")])).statusCode).toBe(200);
  });

  it("familiar → personal: el otro lo recibe en `revoked`; personal → familiar: lo recibe como cambio", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [crear(id, "Era común", "family")]);
    const antes = await pull(helena);
    expect(antes.changes).toHaveLength(1);

    await push(sergio, [editar(id, 1, "Era común", "personal")]);
    const tras = await pull(helena, antes.next);
    expect(tras.revoked).toEqual([{ entity: "tags", id }]);
    expect(tras.changes).toHaveLength(0);
    expect(nombres(await pull(helena))).toEqual([]);

    await push(sergio, [editar(id, 2, "Vuelve a ser común", "family")]);
    const otra = await pull(helena, tras.next);
    expect(otra.changes[0]).toMatchObject({ id, version: 3, data: { name: "Vuelve a ser común", scope: "family" } });
  });

  it("una lápida de un registro personal solo la recibe su dueño", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [crear(id, "Privado", "personal")]);
    await push(sergio, [borrar(id, 1)]);
    expect(nombres(await pull(helena))).toEqual([]);
    expect((await pull(sergio)).changes[0]?.deletedAt).not.toBeNull();
  });

  it("otra familia no ve ni escribe nada de esta (ni aunque conozca el id)", async () => {
    const { sergio } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [crear(id, "Común", "family")]);
    const intrusa = await crearOtraFamilia();
    expect((await pull(intrusa)).changes).toHaveLength(0);
    expect((await push(intrusa, [editar(id, 1, "x", "family")])).statusCode).toBe(403);
    expect((await push(intrusa, [crear(id, "x", "family")])).statusCode).toBe(403);
    expect((await pull(sergio)).changes[0]?.data.name).toBe("Común");
  });
});

describe("actividad (docs/PRIVACY.md §5)", () => {
  it("los cambios familiares generan eventos con un resumen redactado en el servidor", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(helena, [crear(id, "Viajes", "family")]);
    await push(helena, [editar(id, 1, "Viajes 2027", "family")]);
    await push(helena, [borrar(id, 2)]);
    const p = await pull(sergio);
    expect(p.activity.map((a) => a.summary)).toEqual([
      "Helena ha creado la etiqueta «Viajes»",
      "Helena ha editado la etiqueta «Viajes 2027»",
      "Helena ha borrado la etiqueta «Viajes 2027»",
    ]);
  });

  it("los registros personales no generan NINGÚN evento y no se filtran por actividad", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [crear(id, "Regalo para Helena", "personal")]);
    await push(sergio, [editar(id, 1, "Regalo para Helena 2", "personal")]);
    await push(sergio, [borrar(id, 2)]);
    const [filas] = await e.pool.query("SELECT COUNT(*) AS n FROM activity_events");
    expect((filas as Array<{ n: number }>)[0]?.n).toBe(0);
    expect((await pull(helena)).activity).toEqual([]);
  });

  it("pasar un registro familiar a personal no deja un evento que delate su nombre nuevo", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [crear(id, "Común", "family")]);
    await push(sergio, [editar(id, 1, "Ahora es privado", "personal")]);
    const textos = (await pull(helena)).activity.map((a) => a.summary).join("|");
    expect(textos).not.toContain("Ahora es privado");
  });
});

/** Segunda familia, creada directamente en la base de datos (el registro está cerrado). */
async function crearOtraFamilia(): Promise<Usuario> {
  const { hashClave } = await import("../src/auth/password.js");
  const { COSTE, CLAVE } = await import("./helpers/entorno.js");
  const userId = uuidv7();
  const familyId = uuidv7();
  const hash = await hashClave(CLAVE, COSTE);
  await e.pool.query("INSERT INTO users (id, email, password_hash, display_name, created_at) VALUES (?, 'intrusa@example.com', ?, 'Intrusa', UTC_TIMESTAMP(3))", [userId, hash]);
  await e.pool.query("INSERT INTO families (id, name, created_by, created_at) VALUES (?, 'Otra casa', ?, UTC_TIMESTAMP(3))", [familyId, userId]);
  await e.pool.query("INSERT INTO family_members (family_id, user_id, role, color, joined_at) VALUES (?, ?, 'owner', '#000', UTC_TIMESTAMP(3))", [familyId, userId]);
  return e.login("intrusa@example.com");
}
