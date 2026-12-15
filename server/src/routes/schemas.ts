import { z } from "zod";

// Validación de entrada (Zod). Debe coincidir con contract/openapi.yaml.
const correo = z.string().trim().max(254).pipe(z.email());

export const loginSchema = z.object({
  email: correo,
  password: z.string().min(1).max(256),
  deviceName: z.string().trim().min(1).max(80),
});

export const refreshSchema = z.object({ refreshToken: z.string().min(1).max(256) });

export const aceptarInvitacionSchema = z.object({
  code: z.string().min(8).max(16),
  email: correo,
  password: z.string().min(12).max(256),
  displayName: z.string().trim().min(1).max(60),
  deviceName: z.string().trim().min(1).max(80),
});

export const recuperarSchema = z.object({
  email: correo,
  recoveryCode: z.string().min(1).max(64),
  newPassword: z.string().min(12).max(256),
});

export const actualizarMeSchema = z.object({ displayName: z.string().trim().min(1).max(60) });

export const idParamSchema = z.object({ id: z.uuid() });

export const tagDataSchema = z.object({
  name: z.string().trim().min(1).max(80),
  color: z.string().trim().min(1).max(16),
  scope: z.enum(["personal", "family"]),
});

export const pushSchema = z.object({
  changes: z
    .array(
      z.object({
        entity: z.enum(["tags"]),
        id: z.uuid(),
        op: z.enum(["upsert", "delete"]),
        baseVersion: z.number().int().min(0),
        data: tagDataSchema.optional(),
      }),
    )
    .max(200),
});

export const pullQuerySchema = z.object({
  since: z.coerce.number().int().min(0).default(0),
  limit: z.coerce.number().int().min(1).max(500).default(500),
});
