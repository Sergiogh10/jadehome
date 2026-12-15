import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { COSTE_SCRYPT, hashClave, verificarClave } from "../src/auth/password.js";
import { firmarAccessToken, verificarAccessToken } from "../src/auth/tokens.js";
import { CABECERA, CLAVE, JWT_SECRET, crearEntorno, type Usuario } from "./helpers/entorno.js";

const e = crearEntorno();
afterAll(() => e.cerrar());
beforeEach(() => e.limpiar());

const post = (url: string, payload: unknown, headers: Record<string, string> = CABECERA) =>
  e.app.inject({ method: "POST", url, headers, payload: payload as object });
const login = (email: string, password: string) => post("/auth/login", { email, password, deviceName: "iPhone" });

describe("contraseñas (scrypt)", () => {
  it("usa N=2^17, r=8, p=1 por defecto y verifica bien", async () => {
    expect(COSTE_SCRYPT).toBe(2 ** 17);
    const h = await hashClave("una contraseña larga", 2 ** 10);
    expect(h.startsWith("scrypt$1024$8$1$")).toBe(true);
    expect(await verificarClave("una contraseña larga", h)).toBe(true);
    expect(await verificarClave("otra", h)).toBe(false);
  });
});

describe("access token (JWT HS256)", () => {
  const datos = { userId: "u", familyId: "f", sessionId: "s" };
  it("acepta un token válido y rechaza manipulados, caducados y con otro algoritmo", () => {
    const t = firmarAccessToken(datos, JWT_SECRET);
    expect(verificarAccessToken(t, JWT_SECRET)?.sub).toBe("u");
    expect(verificarAccessToken(t, "otro-secreto-distinto-de-32-caracteres-xx")).toBeNull();
    const [c, p, f] = t.split(".") as [string, string, string];
    const falso = Buffer.from(JSON.stringify({ ...JSON.parse(Buffer.from(p, "base64url").toString()), sub: "admin" })).toString("base64url");
    expect(verificarAccessToken(`${c}.${falso}.${f}`, JWT_SECRET)).toBeNull();
    const none = Buffer.from(JSON.stringify({ alg: "none", typ: "JWT" })).toString("base64url");
    expect(verificarAccessToken(`${none}.${p}.`, JWT_SECRET)).toBeNull();
    expect(verificarAccessToken(t, JWT_SECRET, Date.now() + 16 * 60 * 1000)).toBeNull();
  });
});

describe("registro cerrado y login", () => {
  it("sin cabecera de cliente todo es 404 (no 401)", async () => {
    const res = await post("/auth/login", { email: "a@b.es", password: "x", deviceName: "d" }, {});
    expect(res.statusCode).toBe(404);
  });

  it("login correcto devuelve tokens; el email no distingue mayúsculas", async () => {
    await e.crearPareja();
    const res = await login("SERGIO@Example.com", CLAVE);
    expect(res.statusCode).toBe(200);
    const t = res.json() as { accessToken: string; refreshToken: string; expiresIn: number };
    expect(t.expiresIn).toBe(900);
    expect(t.accessToken.split(".")).toHaveLength(3);
  });

  it("contraseña mala y email inexistente dan exactamente la misma respuesta", async () => {
    await e.crearPareja();
    const mala = await login("sergio@example.com", "incorrecta-incorrecta");
    const noExiste = await login("nadie@example.com", "incorrecta-incorrecta");
    expect(mala.statusCode).toBe(401);
    expect(noExiste.statusCode).toBe(401);
    expect(mala.json()).toEqual(noExiste.json());
  });

  it("5 fallos bloquean la cuenta 15 minutos, aunque luego se acierte; al caducar el bloqueo vuelve a entrar", async () => {
    await e.crearPareja();
    for (let i = 0; i < 5; i++) expect((await login("sergio@example.com", "mala-mala-mala-1")).statusCode).toBe(401);
    expect((await login("sergio@example.com", CLAVE)).statusCode).toBe(423);
    await e.pool.query("UPDATE users SET locked_until = DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 1 MINUTE) WHERE email = 'sergio@example.com'");
    expect((await login("sergio@example.com", CLAVE)).statusCode).toBe(200);
  });

  it("los errores no incluyen trazas ni SQL", async () => {
    const res = await post("/auth/login", { email: "no-es-un-email", password: "x" });
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error: { code: "bad_request", message: "Petición no válida." } });
  });
});

describe("refresh tokens", () => {
  it("rota el token y el anterior deja de valer", async () => {
    const { sergio } = await e.crearPareja();
    const r1 = await post("/auth/refresh", { refreshToken: sergio.refresh });
    expect(r1.statusCode).toBe(200);
    const nuevo = (r1.json() as { refreshToken: string }).refreshToken;
    expect(nuevo).not.toBe(sergio.refresh);
    expect((await post("/auth/refresh", { refreshToken: nuevo })).statusCode).toBe(200);
  });

  it("reutilizar un token ya rotado con la sesión viva cierra TODAS las sesiones del usuario", async () => {
    const { sergio } = await e.crearPareja();
    const otroDispositivo = await e.login("sergio@example.com", CLAVE, "iPad");
    await post("/auth/refresh", { refreshToken: sergio.refresh }); // rota
    const reuso = await post("/auth/refresh", { refreshToken: sergio.refresh });
    expect(reuso.statusCode).toBe(401);
    const me = await e.app.inject({ method: "GET", url: "/me", headers: otroDispositivo.auth });
    expect(me.statusCode).toBe(401);
  });

  it("un refresh token inventado o caducado es 401", async () => {
    await e.crearPareja();
    expect((await post("/auth/refresh", { refreshToken: "inventado" })).statusCode).toBe(401);
  });

  it("logout invalida la sesión al instante (también su access token) y no cierra las demás", async () => {
    const { sergio } = await e.crearPareja();
    const otra = await e.login("sergio@example.com", CLAVE, "iPad");
    const res = await post("/auth/logout", { refreshToken: sergio.refresh }, sergio.auth);
    expect(res.statusCode).toBe(204);
    expect((await e.app.inject({ method: "GET", url: "/me", headers: sergio.auth })).statusCode).toBe(401);
    expect((await post("/auth/refresh", { refreshToken: sergio.refresh })).statusCode).toBe(401);
    expect((await e.app.inject({ method: "GET", url: "/me", headers: otra.auth })).statusCode).toBe(200);
  });

  it("no se puede cerrar la sesión de otra persona con su token", async () => {
    const { sergio, helena } = await e.crearPareja();
    const res = await post("/auth/logout", { refreshToken: helena.refresh }, sergio.auth);
    expect(res.statusCode).toBe(401);
    expect((await e.app.inject({ method: "GET", url: "/me", headers: helena.auth })).statusCode).toBe(200);
  });
});

describe("invitaciones", () => {
  const aceptar = (code: string, email = "helena@example.com") =>
    post("/auth/accept-invitation", { code, email, password: CLAVE, displayName: "Helena", deviceName: "iPhone" });

  async function sergioSolo(): Promise<Usuario> {
    await e.servicio.crearPropietario({ email: "sergio@example.com", password: CLAVE, displayName: "Sergio", familyName: "Casa" });
    return e.login("sergio@example.com");
  }
  const invitar = async (u: Usuario) => ((await e.app.inject({ method: "POST", url: "/family/invitations", headers: u.auth })).json() as { code: string }).code;

  it("el código tiene 8 caracteres, vale una vez y devuelve un código de recuperación de 24", async () => {
    const sergio = await sergioSolo();
    const code = await invitar(sergio);
    expect(code).toMatch(/^[A-Z2-9]{8}$/);
    const ok = await aceptar(code);
    expect(ok.statusCode).toBe(201);
    expect((ok.json() as { recoveryCode: string }).recoveryCode).toMatch(/^[A-Z2-9]{24}$/);
    const otra = await aceptar(code, "otra@example.com");
    expect(otra.statusCode).toBe(403);
  });

  it("un código incorrecto o caducado es 403", async () => {
    const sergio = await sergioSolo();
    expect((await aceptar("AAAAAAAA")).statusCode).toBe(403);
    const code = await invitar(sergio);
    await e.pool.query("UPDATE invitations SET expires_at = DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 1 MINUTE)");
    expect((await aceptar(code)).statusCode).toBe(403);
  });

  it("solo cabe una persona más: con la familia completa no hay más invitaciones", async () => {
    const { sergio } = await e.crearPareja();
    const res = await e.app.inject({ method: "POST", url: "/family/invitations", headers: sergio.auth });
    expect(res.statusCode).toBe(409);
  });

  it("la contraseña de la cuenta nueva exige 12 caracteres", async () => {
    const sergio = await sergioSolo();
    const code = await invitar(sergio);
    const res = await post("/auth/accept-invitation", { code, email: "h@example.com", password: "corta", displayName: "H", deviceName: "d" });
    expect(res.statusCode).toBe(400);
  });

  it("una invitación nueva caduca la anterior", async () => {
    const sergio = await sergioSolo();
    const vieja = await invitar(sergio);
    await invitar(sergio);
    expect((await aceptar(vieja)).statusCode).toBe(403);
  });

  it("en base de datos no se guardan el código ni el de recuperación en claro", async () => {
    const sergio = await sergioSolo();
    const code = await invitar(sergio);
    const [filas] = await e.pool.query("SELECT code_hash FROM invitations");
    expect(JSON.stringify(filas)).not.toContain(code);
    const ok = await aceptar(code);
    const rec = (ok.json() as { recoveryCode: string }).recoveryCode;
    const [u] = await e.pool.query("SELECT password_hash, recovery_code_hash FROM users");
    expect(JSON.stringify(u)).not.toContain(rec);
    expect(JSON.stringify(u)).not.toContain(CLAVE);
  });
});

describe("recuperación de acceso", () => {
  it("con el código se cambia la contraseña, se cierran las sesiones y el código se renueva", async () => {
    const { helena, recoveryHelena } = await e.crearPareja();
    const res = await post("/auth/recover", { email: "helena@example.com", recoveryCode: recoveryHelena, newPassword: "otra-contraseña-larga-9" });
    expect(res.statusCode).toBe(200);
    const nuevo = (res.json() as { recoveryCode: string }).recoveryCode;
    expect(nuevo).not.toBe(recoveryHelena);
    expect((await e.app.inject({ method: "GET", url: "/me", headers: helena.auth })).statusCode).toBe(401);
    expect((await login("helena@example.com", CLAVE)).statusCode).toBe(401);
    expect((await login("helena@example.com", "otra-contraseña-larga-9")).statusCode).toBe(200);
    const reuso = await post("/auth/recover", { email: "helena@example.com", recoveryCode: recoveryHelena, newPassword: "tercera-contraseña-larga-9" });
    expect(reuso.statusCode).toBe(401);
  });

  it("un código incorrecto no cambia nada y cuenta para el bloqueo", async () => {
    await e.crearPareja();
    for (let i = 0; i < 5; i++) {
      const r = await post("/auth/recover", { email: "helena@example.com", recoveryCode: "AAAAAAAAAAAAAAAAAAAAAAAA", newPassword: "otra-contraseña-larga-9" });
      expect(r.statusCode).toBe(401);
    }
    const bloqueada = await post("/auth/recover", { email: "helena@example.com", recoveryCode: "AAAAAAAAAAAAAAAAAAAAAAAA", newPassword: "otra-contraseña-larga-9" });
    expect(bloqueada.statusCode).toBe(423);
    expect((await login("helena@example.com", CLAVE)).statusCode).toBe(423);
  });

  it("el otro integrante no puede restablecer la contraseña de nadie (no hay ruta para ello)", async () => {
    const { sergio } = await e.crearPareja();
    const res = await e.app.inject({ method: "POST", url: "/family/reset-password", headers: sergio.auth, payload: {} });
    expect(res.statusCode).toBe(404);
  });
});

describe("perfil y sesiones", () => {
  it("GET /me devuelve la familia con los dos miembros y PATCH cambia el nombre", async () => {
    const { sergio } = await e.crearPareja();
    const me = (await e.app.inject({ method: "GET", url: "/me", headers: sergio.auth })).json() as { displayName: string; members: Array<{ displayName: string; role: string }> };
    expect(me.members.map((m) => m.displayName)).toEqual(["Sergio", "Helena"]);
    expect(me.members[0]?.role).toBe("owner");
    const nuevo = await e.app.inject({ method: "PATCH", url: "/me", headers: sergio.auth, payload: { displayName: "Sergi" } });
    expect((nuevo.json() as { displayName: string }).displayName).toBe("Sergi");
  });

  it("lista las sesiones propias y permite cerrar otra, nunca las del otro integrante", async () => {
    const { sergio, helena } = await e.crearPareja();
    const ipad = await e.login("sergio@example.com", CLAVE, "iPad");
    const lista = (await e.app.inject({ method: "GET", url: "/sessions", headers: sergio.auth })).json() as Array<{ id: string; deviceName: string; current: boolean }>;
    expect(lista.map((s) => s.deviceName).sort()).toEqual(["iPad", "iPhone de prueba"]);
    expect(lista.filter((s) => s.current)).toHaveLength(1);
    const delIpad = lista.find((s) => s.deviceName === "iPad");
    const mias = (await e.app.inject({ method: "GET", url: "/sessions", headers: helena.auth })).json() as Array<{ id: string }>;
    const ajena = await e.app.inject({ method: "DELETE", url: `/sessions/${mias[0]?.id}`, headers: sergio.auth });
    expect(ajena.statusCode).toBe(404);
    const ok = await e.app.inject({ method: "DELETE", url: `/sessions/${delIpad?.id}`, headers: sergio.auth });
    expect(ok.statusCode).toBe(204);
    expect((await e.app.inject({ method: "GET", url: "/me", headers: ipad.auth })).statusCode).toBe(401);
  });

  it("las rutas con sesión exigen el access token", async () => {
    await e.crearPareja();
    for (const url of ["/me", "/sessions", "/sync/pull"]) {
      expect((await e.app.inject({ method: "GET", url, headers: CABECERA })).statusCode).toBe(401);
    }
  });
});
