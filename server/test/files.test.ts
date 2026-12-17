import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { uuidv7 } from "../src/lib/uuid.js";
import { CABECERA, crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

const JPEG = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4]);
const subir = (cabeceras: Record<string, string>, id: string, cuerpo: Buffer = JPEG, tipo = "image/jpeg") =>
  e.app.inject({ method: "PUT", url: `/files/${id}`, headers: { ...cabeceras, "content-type": tipo }, payload: cuerpo });
const bajar = (cabeceras: Record<string, string>, id: string) => e.app.inject({ method: "GET", url: `/files/${id}`, headers: cabeceras });
const push = (u: Usuario, entity: string, id: string, data: Record<string, unknown>, op: "upsert" | "delete" = "upsert", baseVersion = 0) =>
  e.app.inject({ method: "POST", url: "/sync/push", headers: u.auth, payload: { changes: [{ entity, id, op, baseVersion, ...(op === "upsert" ? { data } : {}) }] } });
const deseo = { type: "product", name: "Botas", url: null, approxPriceCents: null, size: null, color: null, variant: null, category: null, priority: "low", description: null, addedOn: "2026-12-01", obtained: false };

describe("fotos", () => {
  it("la sube una persona, la ve la familia y repetir la subida no cambia nada", async () => {
    const { sergio, helena } = await e.crearPareja();
    const id = uuidv7();
    expect((await subir(helena.auth, id)).statusCode).toBe(204);
    expect((await subir(helena.auth, id, Buffer.from([0xff, 0xd8, 0xff, 9]))).statusCode).toBe(204);
    const r = await bajar(sergio.auth, id);
    expect(r.statusCode).toBe(200);
    expect(r.headers["content-type"]).toBe("image/jpeg");
    expect(r.rawPayload.equals(JPEG)).toBe(true);
    expect((await subir(sergio.auth, id)).statusCode).toBe(403);
  });

  it("otra familia no la ve ni la pisa, y sin sesión no hay nada", async () => {
    const { helena } = await e.crearPareja();
    const otro = await e.crearOtraFamilia();
    const id = uuidv7();
    await subir(helena.auth, id);
    expect((await bajar(otro.auth, id)).statusCode).toBe(404);
    expect((await subir(otro.auth, id)).statusCode).toBe(403);
    expect((await bajar(CABECERA, id)).statusCode).toBe(401);
    expect((await subir(CABECERA, uuidv7())).statusCode).toBe(401);
  });

  it("solo admite JPEG y no acepta rutas como id", async () => {
    const { helena } = await e.crearPareja();
    expect((await subir(helena.auth, uuidv7(), Buffer.from("<svg onload=alert(1)>"))).statusCode).toBe(400);
    expect((await subir(helena.auth, uuidv7(), JPEG, "image/png")).statusCode).toBe(415);
    expect((await subir(helena.auth, "..%2F..%2Fetc")).statusCode).toBe(400);
  });

  it("solo se ponen fotos propias en deseos propios", async () => {
    const { sergio, helena } = await e.crearPareja();
    const w = uuidv7();
    await push(helena, "wishes", w, deseo);
    const foto = uuidv7();
    await subir(helena.auth, foto);
    const registro = uuidv7();
    expect((await push(helena, "wish_images", registro, { wishId: w, attachmentId: foto, position: 0 })).statusCode).toBe(200);
    expect((await push(sergio, "wish_images", uuidv7(), { wishId: w, attachmentId: foto, position: 1 })).statusCode).toBe(403);
    expect((await push(sergio, "wish_images", registro, {}, "delete", 1)).statusCode).toBe(403);
    const mio = uuidv7();
    await push(sergio, "wishes", mio, deseo);
    expect((await push(sergio, "wish_images", uuidv7(), { wishId: mio, attachmentId: foto, position: 0 })).statusCode).toBe(403);
  });
});
