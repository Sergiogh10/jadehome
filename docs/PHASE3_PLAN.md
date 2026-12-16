# Fase 3 — Cocina: plan de trabajo

Decisiones (2026-12-16, tomadas sobre los documentos; se pueden revertir):
- **Recetas y menú son siempre familiares.** No hay recetas personales (el lienzo habla de «el recetario de Helena» como autoría, no como ámbito).
- **Fotos aplazadas.** `/files` sigue siendo un esqueleto (ver ARCHITECTURE §4.3), así que `cover_attachment_id` y `recipe_images` no se crean todavía. La receta usa una ilustración por defecto. Se retoma cuando exista el módulo de archivos.
- **`cook_meal` recibe las cantidades ya corregidas.** La app calcula la propuesta (ingredientes de la receta × comensales frente a la despensa), la persona la corrige y el servidor solo aplica lo que le llega, de forma atómica e idempotente.
- **`generate_shopping_from_plan` es conservador con las unidades.** Solo resta despensa cuando la unidad coincide; si no, añade el ingrediente entero. Nunca duplica un artículo abierto del mismo producto.
- Sin IA (regla 5): ni sugerencias de recetas ni «qué cocino hoy». Solo reglas y cálculos.

## 3A. Recetario
Tablas (familiares): `recipes`, `recipe_ingredients`, `recipe_steps`. Ingredientes enlazados a productos (opcionales), ajuste de comensales (escala cantidades en la app), favoritas, valoración, categorías, dificultad, tiempos. Pantallas: lista con búsqueda y favoritas, ficha (lienzo `RecipeMobile`), editor.

## 3B. Menú semanal y comandos
Tablas: `meal_slots`, `meal_plan_entries`. Semana de lunes a domingo, momentos configurables (Desayuno, Comida, Cena + propios), disponibilidad de ingredientes según la despensa. Comandos `POST /commands/generate_shopping_from_plan` y `POST /commands/cook_meal`.

## 3C. Modo cocina y bloque de Inicio
Modo cocina (lienzo `CookMode`): pasos grandes, temporizadores, comensales, pantalla siempre encendida (`isIdleTimerDisabled`), y al terminar propone descontar de la despensa con cantidades corregibles. Bloque «Menú del día» en Inicio.

## Cierre de cada hito
Contrato → esquema/migración → servicio con **tests de privacidad** → `JadeCore` → pantallas con estados vacío, carga, error y sin conexión → capturas en simulador → commit local. Revisión de seguridad al cerrar 3B (comandos atómicos). Push solo con permiso explícito.
