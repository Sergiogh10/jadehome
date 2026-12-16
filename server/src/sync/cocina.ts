import { z } from "zod";
import { mealPlanEntries, mealSlots, products, recipeIngredients, recipes, recipeSteps } from "../db/schema.js";
import { exigirEnFamilia } from "./compra.js";
import { definirEntidad } from "./entidades.js";

// Cocina (docs/DATA_MODEL.md §6, docs/PHASE3_PLAN.md). Todo es familiar. Sin fotos hasta que exista /files.

const texto = (max: number) => z.string().trim().min(1).max(max);
const opc = (max: number) => z.string().trim().max(max).nullish();
const vacioANulo = (s: string | null | undefined): string | null => (s && s.length > 0 ? s : null);
const nulo = <T>(v: T | null | undefined): T | null => v ?? null;
const minutos = z.number().int().min(0).max(24 * 60).nullish();

export const recetas = definirEntidad({
  nombre: "recipes",
  tabla: recipes,
  scopeFijo: "family",
  actividad: "solo-alta",
  schema: z.object({
    name: texto(120),
    servings: z.number().int().min(1).max(100),
    prepMinutes: minutos,
    cookMinutes: minutos,
    difficulty: z.enum(["easy", "medium", "hard"]),
    categories: z.array(texto(40)).max(12).nullish(),
    source: opc(160),
    rating: z.number().int().min(0).max(5).nullish(),
    isFavorite: z.boolean(),
  }),
  aColumnas: (d) => ({
    name: d.name, servings: d.servings, prepMinutes: nulo(d.prepMinutes), cookMinutes: nulo(d.cookMinutes), difficulty: d.difficulty,
    categories: nulo(d.categories), source: vacioANulo(d.source), rating: nulo(d.rating), isFavorite: d.isFavorite,
  }),
  aDatos: (f) => ({
    name: String(f["name"]), servings: Number(f["servings"]), prepMinutes: nulo(f["prepMinutes"] as number | null), cookMinutes: nulo(f["cookMinutes"] as number | null),
    difficulty: f["difficulty"] as "easy" | "medium" | "hard", categories: nulo(f["categories"] as string[] | null), source: nulo(f["source"] as string | null),
    rating: nulo(f["rating"] as number | null), isFavorite: Boolean(f["isFavorite"]),
  }),
  descripcion: (d) => `la receta «${d.name}»`,
  verboAlta: "ha guardado",
});

export const ingredientes = definirEntidad({
  nombre: "recipe_ingredients",
  tabla: recipeIngredients,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({
    recipeId: z.uuid(),
    productId: z.uuid().nullish(),
    name: texto(120),
    quantity: z.number().min(0).max(1_000_000).nullish(),
    unit: opc(16),
    optional: z.boolean(),
    position: z.number().int().min(0).max(1000),
  }),
  aColumnas: (d) => ({
    recipeId: d.recipeId, productId: nulo(d.productId), name: d.name, quantity: nulo(d.quantity), unit: vacioANulo(d.unit), optional: d.optional, position: d.position,
  }),
  aDatos: (f) => ({
    recipeId: String(f["recipeId"]), productId: nulo(f["productId"] as string | null), name: String(f["name"]), quantity: nulo(f["quantity"] as number | null),
    unit: nulo(f["unit"] as string | null), optional: Boolean(f["optional"]), position: Number(f["position"]),
  }),
  descripcion: (d) => `el ingrediente «${d.name}»`,
  async validarRelaciones(tx, v, d) {
    await exigirEnFamilia(tx, recipes, v, d.recipeId);
    await exigirEnFamilia(tx, products, v, d.productId);
  },
});

export const pasos = definirEntidad({
  nombre: "recipe_steps",
  tabla: recipeSteps,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({
    recipeId: z.uuid(),
    position: z.number().int().min(0).max(1000),
    text: texto(1000),
    timerSeconds: z.number().int().min(1).max(24 * 3600).nullish(),
  }),
  aColumnas: (d) => ({ recipeId: d.recipeId, position: d.position, text: d.text, timerSeconds: nulo(d.timerSeconds) }),
  aDatos: (f) => ({ recipeId: String(f["recipeId"]), position: Number(f["position"]), text: String(f["text"]), timerSeconds: nulo(f["timerSeconds"] as number | null) }),
  descripcion: () => "un paso de receta",
  validarRelaciones: (tx, v, d) => exigirEnFamilia(tx, recipes, v, d.recipeId),
});

export const momentos = definirEntidad({
  nombre: "meal_slots",
  tabla: mealSlots,
  scopeFijo: "family",
  actividad: "nunca",
  schema: z.object({ name: texto(40), position: z.number().int().min(0).max(100), enabled: z.boolean() }),
  aColumnas: (d) => ({ name: d.name, position: d.position, enabled: d.enabled }),
  aDatos: (f) => ({ name: String(f["name"]), position: Number(f["position"]), enabled: Boolean(f["enabled"]) }),
  descripcion: (d) => `el momento «${d.name}»`,
});

export const entradasMenu = definirEntidad({
  nombre: "meal_plan_entries",
  tabla: mealPlanEntries,
  scopeFijo: "family",
  actividad: "nunca", // «ha cocinado…» lo escribe el comando cook_meal, que sí conoce el nombre de la receta
  schema: z
    .object({
      date: z.iso.date(),
      slotId: z.uuid(),
      recipeId: z.uuid().nullish(),
      freeText: opc(160),
      servings: z.number().int().min(1).max(100),
      cookedAt: z.iso.datetime().nullish(),
    })
    .refine((d) => !!d.recipeId || !!d.freeText?.length, "Una comida lleva una receta o un texto libre."),
  aColumnas: (d) => ({
    date: d.date, slotId: d.slotId, recipeId: nulo(d.recipeId), freeText: vacioANulo(d.freeText), servings: d.servings, cookedAt: d.cookedAt ? new Date(d.cookedAt) : null,
  }),
  aDatos: (f) => ({
    date: String(f["date"]), slotId: String(f["slotId"]), recipeId: nulo(f["recipeId"] as string | null), freeText: nulo(f["freeText"] as string | null),
    servings: Number(f["servings"]), cookedAt: f["cookedAt"] ? (f["cookedAt"] as Date).toISOString() : null,
  }),
  descripcion: () => "una comida del menú",
  async validarRelaciones(tx, v, d) {
    await exigirEnFamilia(tx, mealSlots, v, d.slotId);
    await exigirEnFamilia(tx, recipes, v, d.recipeId);
  },
});
