import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

interface Cambio { entity: string; id: string; op: "upsert" | "delete"; baseVersion: number; data?: Record<string, unknown> }
interface Registro { entity: string; id: string; version: number; deletedAt: string | null; data: Record<string, unknown> }
interface Pull { changes: Registro[]; activity: Array<{ summary: string }>; revoked: Array<{ id: string }> }

const push = (u: Usuario, changes: Cambio[]) => e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes } });
async function pull(u: Usuario): Promise<Pull> {
  const res = await e.app.inject({ method: "GET", url: "/sync/pull?since=0&limit=500", headers: u.auth });
  return res.json() as Pull;
}
const de = (p: Pull, entity: string) => p.changes.filter((c) => c.entity === entity && !c.deletedAt);
const alta = (entity: string, id: string, data: Record<string, unknown>): Cambio => ({ entity, id, op: "upsert", baseVersion: 0, data });
const tarea = (scope: "personal" | "family", extra: Record<string, unknown> = {}) => ({
  scope, listId: null, parentId: null, title: "Sacar la basura", notes: null, assignment: "unassigned", assigneeId: null, rotation: null,
  priority: "none", dueDate: "2026-12-17", dueTime: null, rrule: null, roomId: null, completedAt: null, completedBy: null, ...extra,
});

describe("tareas: lo básico", () => {
  it("una tarea familiar asignada a Helena la ven los dos; una personal solo su dueño", async () => {
    const { sergio, helena } = await e.crearPareja();
    const fam = uuidv7(), per = uuidv7();
    await push(sergio, [
      alta("tasks", fam, tarea("family", { assignment: "assigned", assigneeId: helena.userId, rrule: "FREQ=WEEKLY;BYDAY=MO" })),
      alta("tasks", per, tarea("personal", { title: "Pedir cita médica" })),
    ]);
    expect(de(await pull(helena), "tasks").map((t) => t.id)).toEqual([fam]);
    expect(de(await pull(sergio), "tasks").map((t) => t.id).sort()).toEqual([fam, per].sort());
  });

  it("turnos alternos: guarda el orden y exige dos personas de la familia", async () => {
    const { sergio, helena } = await e.crearPareja();
    const ok = await push(sergio, [alta("tasks", uuidv7(), tarea("family", { assignment: "rotating", rotation: [sergio.userId, helena.userId] }))]);
    expect(ok.statusCode).toBe(200);
    expect((await push(sergio, [alta("tasks", uuidv7(), tarea("family", { assignment: "rotating", rotation: [sergio.userId] }))])).statusCode).toBe(400);
    const ajena = await e.crearOtraFamilia();
    expect((await push(sergio, [alta("tasks", uuidv7(), tarea("family", { assignment: "rotating", rotation: [sergio.userId, ajena.userId] }))])).statusCode).toBe(403);
  });

  it("valida: asignada sin responsable, personal asignada, hora rara o prioridad inventada dan 400", async () => {
    const { sergio, helena } = await e.crearPareja();
    for (const extra of [
      { assignment: "assigned" }, { scope: "personal", assignment: "assigned", assigneeId: helena.userId }, { dueTime: "25:99" }, { priority: "urgentisima" },
    ]) {
      expect((await push(sergio, [alta("tasks", uuidv7(), tarea("family", extra))])).statusCode).toBe(400);
    }
  });

  it("subtareas: cuelgan de la tarea y una tarea familiar no puede colgar de una personal", async () => {
    const { sergio, helena } = await e.crearPareja();
    const padre = uuidv7(), personal = uuidv7();
    await push(sergio, [alta("tasks", padre, tarea("family", { title: "Limpiar la cocina" })), alta("tasks", personal, tarea("personal"))]);
    const hija = uuidv7();
    expect((await push(helena, [alta("tasks", hija, tarea("family", { title: "Nevera", parentId: padre }))])).statusCode).toBe(200);
    expect((await push(sergio, [alta("tasks", uuidv7(), tarea("family", { parentId: personal }))])).statusCode).toBe(403);
    // Helena no puede colgar nada de la tarea personal de Sergio ni siquiera sabiendo su id.
    expect((await push(helena, [alta("tasks", uuidv7(), tarea("personal", { parentId: personal }))])).statusCode).toBe(403);
  });

  it("estancia, lista y tarea: no se pueden enlazar los de otra familia", async () => {
    const { sergio } = await e.crearPareja();
    const ajena = await e.crearOtraFamilia();
    const room = uuidv7(), lista = uuidv7();
    await push(ajena, [alta("rooms", room, { name: "Cocina", type: "kitchen" }), alta("task_lists", lista, { name: "Suya", icon: "x", scope: "family" })]);
    expect((await push(sergio, [alta("tasks", uuidv7(), tarea("family", { roomId: room }))])).statusCode).toBe(403);
    expect((await push(sergio, [alta("tasks", uuidv7(), tarea("family", { listId: lista }))])).statusCode).toBe(403);
  });
});

describe("tareas: historial y privacidad", () => {
  it("completar una tarea familiar deja un evento «ha completado»; una personal, ninguno", async () => {
    const { sergio, helena } = await e.crearPareja();
    const fam = uuidv7(), per = uuidv7();
    await push(sergio, [alta("tasks", fam, tarea("family")), alta("tasks", per, tarea("personal", { title: "Secreta" }))]);
    const ahora = new Date().toISOString();
    expect((await push(sergio, [alta("task_completions", uuidv7(), { scope: "family", taskId: fam, taskTitle: "Sacar la basura", completedBy: sergio.userId, completedAt: ahora })])).statusCode).toBe(200);
    expect((await push(sergio, [alta("task_completions", uuidv7(), { scope: "personal", taskId: per, taskTitle: "Secreta", completedBy: sergio.userId, completedAt: ahora })])).statusCode).toBe(200);
    const p = await pull(helena);
    expect(p.activity.some((a) => a.summary.includes("ha completado la tarea «Sacar la basura»"))).toBe(true);
    expect(p.activity.some((a) => a.summary.includes("Secreta"))).toBe(false);
    expect(de(p, "task_completions")).toHaveLength(1);
  });

  it("el historial hereda el ámbito de su tarea: no se puede declarar familiar lo hecho en una tarea personal", async () => {
    const { sergio, helena } = await e.crearPareja();
    const per = uuidv7();
    await push(sergio, [alta("tasks", per, tarea("personal"))]);
    const dato = { taskId: per, taskTitle: "Privada", completedBy: sergio.userId, completedAt: new Date().toISOString() };
    expect((await push(sergio, [alta("task_completions", uuidv7(), { scope: "family", ...dato })])).statusCode).toBe(403);
    expect((await push(helena, [alta("task_completions", uuidv7(), { scope: "personal", ...dato, completedBy: helena.userId })])).statusCode).toBe(403);
  });

  it("pasar una tarea de familiar a personal la revoca al otro integrante", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [alta("tasks", id, tarea("family"))]);
    expect(de(await pull(helena), "tasks")).toHaveLength(1);
    await push(sergio, [{ entity: "tasks", id, op: "upsert", baseVersion: 1, data: tarea("personal") }]);
    const p = await pull(helena);
    expect(p.revoked.map((r) => r.id)).toContain(id);
  });

  it("otra familia no ve nada de las tareas", async () => {
    const { sergio } = await e.crearPareja();
    await push(sergio, [alta("tasks", uuidv7(), tarea("family"))]);
    const intrusa = await e.crearOtraFamilia();
    expect((await pull(intrusa)).changes).toHaveLength(0);
  });
});

describe("privacidad por tabla: lo personal ajeno no se toca", () => {
  it("el otro integrante no puede modificar ni borrar tareas, listas ni historial personales (403)", async () => {
    const { sergio, helena } = await e.crearPareja();
    const tarea_ = uuidv7(), lista = uuidv7(), hecho = uuidv7();
    await push(sergio, [
      alta("tasks", tarea_, tarea("personal", { title: "Mía" })),
      alta("task_lists", lista, { name: "Privada", icon: "x", scope: "personal" }),
    ]);
    await push(sergio, [alta("task_completions", hecho, { scope: "personal", taskId: tarea_, taskTitle: "Mía", completedBy: sergio.userId, completedAt: new Date().toISOString() })]);
    const intentos: Cambio[] = [
      { entity: "tasks", id: tarea_, op: "upsert", baseVersion: 1, data: tarea("family", { title: "Robada" }) },
      { entity: "tasks", id: tarea_, op: "delete", baseVersion: 1 },
      { entity: "task_lists", id: lista, op: "upsert", baseVersion: 1, data: { name: "Robada", icon: "x", scope: "family" } },
      { entity: "task_lists", id: lista, op: "delete", baseVersion: 1 },
      { entity: "task_completions", id: hecho, op: "delete", baseVersion: 1 },
    ];
    for (const c of intentos) expect((await push(helena, [c])).statusCode).toBe(403);
    // Y nada de eso ha cambiado ni se ha filtrado.
    expect((await pull(helena)).changes).toHaveLength(0);
    const mio = (await pull(sergio)).changes.find((c) => c.id === tarea_);
    expect(mio?.data["title"]).toBe("Mía");
  });

  it("solo el dueño puede pasar una tarea familiar a personal", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    await push(sergio, [alta("tasks", id, tarea("family"))]);
    expect((await push(helena, [{ entity: "tasks", id, op: "upsert", baseVersion: 1, data: tarea("personal") }])).statusCode).toBe(403);
    expect(de(await pull(sergio), "tasks")).toHaveLength(1);
  });
});

