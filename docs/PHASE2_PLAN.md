# Fase 2 — Lo de cada día: plan de trabajo

Decisiones (2026-12-16):
- El gasto de `confirm_purchase` se guarda **solo en `purchases`** (total y `paid_scope`). Las tablas `fin_*` llegan en la Fase 5 y entonces se convierte en transacción.
- Orden: **Compra → Despensa → Tareas → Jade → Inicio/creación rápida/actividad.**
- Escáner de código de barras con VisionKit y **catálogo propio** (`products.barcode`); nada de APIs externas (regla 7).

## 2A. Sync por entidades (cimiento)
El motor actual solo conoce `tags`. Se convierte en un registro de entidades en el servidor y en la app.
- Servidor: interfaz `EntidadSync` (tabla, esquema Zod del `data`, ámbito fijo o libre, validación de relaciones, texto de actividad). `push`/`pull` iteran sobre el registro. `tags` pasa a ser la primera entrada; sus tests no cambian.
- Contrato: `SyncChange.entity` y `data` pasan a una unión discriminada por `entity`.
- App: protocolo `SyncableRecord` en `JadeCore`; el motor y la bandeja de salida dejan de nombrar `Tag`.
- Regla de relaciones: un registro solo puede apuntar a ids de **su misma familia** y visibles para quien escribe (listas, productos…). Test de privacidad por cada relación.

## 2B. Lista de la compra
Tablas: `stores`, `products`, `shopping_lists`, `shopping_items` (siempre familiares). Varias listas, supermercados con orden de pasillos, categorías, modo supermercado a una mano, marcar con un toque, quién añadió y quién compró, productos habituales e historial.

## 2C. Despensa y `confirm_purchase`
Tablas: `pantry_locations`, `pantry_items`, `pantry_movements`, `purchases`. Seguimiento exacto y simple, caducidades, agotados, regla de reposición (sin duplicar), escáner. Comando `POST /commands/confirm_purchase` atómico: marca productos, crea `purchases`, suma a despensa.

## 2D. Tareas del hogar
Tablas: `task_lists`, `tasks`, `task_completions` (ámbito variable). Asignación, turnos alternos, recurrencias RRULE, subtareas; vistas Hoy / Semana / Por persona / Por estancia (necesita `rooms`, mínimo).

## 2E. Jade
Tablas: `pets`, `pet_events`, `pet_schedules`. Perfil, acciones rápidas, última acción con quién y cuándo, recordatorios y peso (Swift Charts).

## 2F. Inicio, creación rápida y actividad
Bloques de compra, tareas, Jade y actividad; personalizar y reordenar; creación rápida de producto y tarea; centro de actividad familiar.

## Cierre de cada hito
Contrato → esquema/migración → repos y servicio con **tests de privacidad** → `JadeCore` → pantallas con estados vacío, carga, error y sin conexión → capturas en simulador → commit local. Revisión de seguridad al cerrar 2A y 2C (sync y comando atómico). Push solo con permiso explícito.
