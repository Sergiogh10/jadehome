import { describe, expect, it } from "vitest";
import { parseEnv } from "../src/lib/env.js";

const valido = {
  NODE_ENV: "test",
  DATABASE_URL: "mysql://u:p@127.0.0.1:3306/jadehome",
  CLIENT_KEY: "una-clave-de-prueba-de-32-caracteres!",
  JWT_SECRET: "una-clave-jwt-de-prueba-de-32-caracteres",
};

describe("parseEnv", () => {
  it("acepta una configuración válida y aplica el puerto por defecto", () => {
    const env = parseEnv(valido);
    expect(env.PORT).toBe(3000);
    expect(env.NODE_ENV).toBe("test");
  });

  it("convierte PORT a número", () => {
    expect(parseEnv({ ...valido, PORT: "8080" }).PORT).toBe(8080);
  });

  it("falla con mensaje en español si falta DATABASE_URL", () => {
    const sinUrl: Record<string, string | undefined> = { ...valido, DATABASE_URL: undefined };
    expect(() => parseEnv(sinUrl)).toThrow(/DATABASE_URL/);
    expect(() => parseEnv(sinUrl)).toThrow(/Variables de entorno no válidas/);
  });

  it("exige JWT_SECRET de al menos 32 caracteres", () => {
    expect(() => parseEnv({ ...valido, JWT_SECRET: undefined })).toThrow(/JWT_SECRET/);
    expect(() => parseEnv({ ...valido, JWT_SECRET: "corta" })).toThrow(/JWT_SECRET/);
  });

  it("rechaza una CLIENT_KEY demasiado corta", () => {
    expect(() => parseEnv({ ...valido, CLIENT_KEY: "corta" })).toThrow(/CLIENT_KEY/);
  });

  it("rechaza una DATABASE_URL que no es mysql", () => {
    expect(() => parseEnv({ ...valido, DATABASE_URL: "postgres://x" })).toThrow(/DATABASE_URL/);
  });
});
