import { z } from "zod";

const esquema = z.object({
  NODE_ENV: z.enum(["development", "test", "production"]).default("development"),
  PORT: z.coerce.number().int().min(1).max(65535).default(3000),
  DATABASE_URL: z
    .string({ error: "falta DATABASE_URL" })
    .refine((v) => v.startsWith("mysql://"), "debe empezar por mysql://"),
  CLIENT_KEY: z.string({ error: "falta CLIENT_KEY" }).min(32, "debe tener al menos 32 caracteres"),
  JWT_SECRET: z.string({ error: "falta JWT_SECRET" }).min(32, "debe tener al menos 32 caracteres"),
  // Fases posteriores

  FIELD_ENCRYPTION_KEY: z.string().min(32).optional(),
  FILES_DIR: z.string().min(1).optional(),
});

export type Env = z.infer<typeof esquema>;

/** Valida las variables de entorno. Nunca incluye los valores en el mensaje de error. */
export function parseEnv(source: Record<string, string | undefined>): Env {
  const resultado = esquema.safeParse(source);
  if (!resultado.success) {
    const detalle = resultado.error.issues
      .map((i) => `  - ${i.path.join(".") || "(raíz)"}: ${i.message}`)
      .join("\n");
    throw new Error(`Variables de entorno no válidas:\n${detalle}`);
  }
  return resultado.data;
}
