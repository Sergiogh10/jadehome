import { z } from "zod";
import { tags } from "../db/schema.js";
import { definirEntidad } from "./entidades.js";
import type { EntidadSync } from "./entidades.js";
import { articulos, listas, productos, tiendas } from "./compra.js";
import { entradasMenu, ingredientes, momentos, pasos, recetas } from "./cocina.js";
import { eventosMascota, mascotas, rutinasMascota } from "./jade.js";
import { estancias, finalizaciones, listasTareas, tareas } from "./tareas.js";
import { aportacionesObjetivo, categoriasFin, cuentas, movimientosFin, objetivos, presupuestos, reglasRecurrentes, valoraciones, suscripciones, historialPrecios } from "./finanzas.js";
import { aportacionesComunes, deudasComunes, seguros, suministros } from "./comun.js";
import { colecciones, deseos, favoritos, fotosDeseo, planes, planesEnColeccion, reservas } from "./deseos.js";
import { destinos, enlaces, equipaje, experiencias, itinerario, logros, parches, preferenciasDestino, reservasViaje, viajes, visitas } from "./viajes.js";
import { articulosDespensa, compras, movimientos, ubicaciones } from "./despensa.js";

// Registro de entidades que viajan por /sync. Para añadir una entidad nueva: tabla en db/schema.ts,
// una entrada aquí y su esquema en contract/openapi.yaml.

const tagData = z.object({
  name: z.string().trim().min(1).max(80),
  color: z.string().trim().min(1).max(16),
  scope: z.enum(["personal", "family"]),
});

const etiquetas = definirEntidad({
  nombre: "tags",
  tabla: tags,
  scopeFijo: null,
  schema: tagData,
  aColumnas: (d) => ({ name: d.name, color: d.color }),
  aDatos: (f) => ({ name: String(f["name"]), color: String(f["color"]), scope: f["scope"] === "family" ? ("family" as const) : ("personal" as const) }),
  descripcion: (d) => `la etiqueta «${d.name}»`,
});

export const ENTIDADES: ReadonlyMap<string, EntidadSync> = new Map([etiquetas, tiendas, productos, listas, articulos, ubicaciones, articulosDespensa, movimientos, compras, estancias, listasTareas, tareas, finalizaciones, mascotas, eventosMascota, rutinasMascota, recetas, ingredientes, pasos, momentos, entradasMenu, cuentas, categoriasFin, movimientosFin, reglasRecurrentes, presupuestos, objetivos, aportacionesObjetivo, valoraciones, suscripciones, historialPrecios, aportacionesComunes, deudasComunes, seguros, suministros, deseos, fotosDeseo, reservas, planes, favoritos, colecciones, planesEnColeccion, visitas, parches, logros, destinos, preferenciasDestino, viajes, itinerario, reservasViaje, equipaje, experiencias, enlaces].map((e) => [e.nombre, e] as const));

export function entidadPorNombre(nombre: string): EntidadSync | undefined {
  return ENTIDADES.get(nombre);
}
