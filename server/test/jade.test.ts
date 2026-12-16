import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

interface Cambio { entity: string; id: string; op: "upsert" | "delete"; baseVersion: number; data?: Record<string, unknown> }
interface Registro { entity: string; id: string; deletedAt: string | null; data: Record<string, unknown> }
interface Pull { changes: Registro[]; activity: Array<{ summary: string }> }

const push = (u: Usuario, changes: Cambio[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
async function pull(u: Usuario): Promise<Pull> {
  return (await e.app.inject({ method: "GET", url: "/sync/pull?since=0&limit=500", headers: u.auth })).json() as Pull;
}
const alta = (entity: string, id: string, data: Record<string, unknown>): Cambio => ({ entity, id, op: "upsert", baseVersion: 0, data });
const jade = { name: "Jade", species: "cat", breed: null, sex: "female", birthDate: "2022-04-10", foodNotes: null, notes: null };
const evento = (petId: string, performedBy: string, extra: Record<string, unknown> = {}) => ({
  petId, type: "fed", occurredAt: new Date().toISOString(), performedBy, value: null, details: null, nextDueOn: null, ...extra,
});

describe("Jade", () => {
  it("la ficha, las acciones y las rutinas las ven y editan los dos", async () => {
    const { sergio, helena } = await e.crearPareja();
    const pet = uuidv7(), ev = uuidv7(), ru = uuidv7();
    const r = await push(sergio, [
      alta("pets", pet, jade),
      alta("pet_events", ev, evento(pet, sergio.userId)),
      alta("pet_schedules", ru, { petId: pet, type: "fed", name: "Pienso noche", rrule: "FREQ=DAILY", timeOfDay: "21:00", dose: "50 g", active: true }),
    ]);
    expect(r.statusCode).toBe(200);
    const p = await pull(helena);
    expect(p.changes.map((c) => c.entity).sort()).toEqual(["pet_events", "pet_schedules", "pets"]);
    // Helena anota algo y Sergio lo ve con su autoría.
    expect((await push(helena, [alta("pet_events", uuidv7(), evento(pet, helena.userId, { type: "medication", details: "Milbemax" }))])).statusCode).toBe(200);
    expect((await pull(sergio)).changes.filter((c) => c.entity === "pet_events")).toHaveLength(2);
  });

  it("una acción deja «ha anotado la comida» en la actividad", async () => {
    const { sergio, helena } = await e.crearPareja();
    const pet = uuidv7();
    await push(sergio, [alta("pets", pet, jade), alta("pet_events", uuidv7(), evento(pet, sergio.userId))]);
    expect((await pull(helena)).activity.some((a) => a.summary.includes("ha anotado la comida"))).toBe(true);
  });

  it("el peso exige un valor en kg y solo se guarda en ese tipo", async () => {
    const { sergio } = await e.crearPareja();
    const pet = uuidv7();
    await push(sergio, [alta("pets", pet, jade)]);
    expect((await push(sergio, [alta("pet_events", uuidv7(), evento(pet, sergio.userId, { type: "weight" }))])).statusCode).toBe(400);
    expect((await push(sergio, [alta("pet_events", uuidv7(), evento(pet, sergio.userId, { type: "weight", value: 4.35 }))])).statusCode).toBe(200);
    const id = uuidv7();
    await push(sergio, [alta("pet_events", id, evento(pet, sergio.userId, { type: "fed", value: 9 }))]);
    const guardado = (await pull(sergio)).changes.find((c) => c.id === id);
    expect(guardado?.data["value"]).toBeNull();
  });

  it("valida: tipo inventado, hora rara, especie inventada → 400", async () => {
    const { sergio } = await e.crearPareja();
    const pet = uuidv7();
    await push(sergio, [alta("pets", pet, jade)]);
    expect((await push(sergio, [alta("pet_events", uuidv7(), evento(pet, sergio.userId, { type: "baile" }))])).statusCode).toBe(400);
    expect((await push(sergio, [alta("pet_schedules", uuidv7(), { petId: pet, type: "fed", name: "x", rrule: "FREQ=DAILY", timeOfDay: "99:99", dose: null, active: true })])).statusCode).toBe(400);
    expect((await push(sergio, [alta("pets", uuidv7(), { ...jade, species: "dragon" })])).statusCode).toBe(400);
  });

  it("no se puede anotar en la mascota de otra familia ni a nombre de alguien ajeno", async () => {
    const { sergio } = await e.crearPareja();
    const ajena = await e.crearOtraFamilia();
    const suya = uuidv7(), mia = uuidv7();
    await push(ajena, [alta("pets", suya, jade)]);
    await push(sergio, [alta("pets", mia, jade)]);
    expect((await push(sergio, [alta("pet_events", uuidv7(), evento(suya, sergio.userId))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("pet_schedules", uuidv7(), { petId: suya, type: "fed", name: "x", rrule: "FREQ=DAILY", timeOfDay: null, dose: null, active: true })])).statusCode).toBe(403);
    expect((await push(sergio, [alta("pet_events", uuidv7(), evento(mia, ajena.userId))])).statusCode).toBe(403);
  });

  it("otra familia no ve nada de Jade", async () => {
    const { sergio } = await e.crearPareja();
    const pet = uuidv7();
    await push(sergio, [alta("pets", pet, jade), alta("pet_events", uuidv7(), evento(pet, sergio.userId))]);
    const intrusa = await e.crearOtraFamilia();
    const p = await pull(intrusa);
    expect(p.changes).toHaveLength(0);
    expect(p.activity).toHaveLength(0);
  });
});
