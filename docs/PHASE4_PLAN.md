# Fase 4 — Finanzas personales: plan de trabajo

Decisiones (2026-12-16; se pueden revertir):
- **Sin E2E** (decidido por Sergio): cifrado de campos en servidor. Ver `docs/PRIVACY.md` §9.
- **Todo `scope = personal` por defecto** y solo lo ve su dueño. Las tablas `fin_*` ya admiten `family` para la fase 5, pero **en la fase 4 la app solo crea personales**. Las suscripciones admiten los dos ámbitos desde ya.
- **El saldo no se guarda**: `current_balance_cents` se calcula en `JadeCore` (saldo inicial + movimientos + ajustes; las valoraciones mandan en inversiones). Así no hay conflictos de sync sobre un campo derivado. (Se retira de la tabla frente a `DATA_MODEL.md`.)
- **Dinero en céntimos enteros** (`BIGINT`/`Int64`), `amount_cents` positivo y el signo lo da `type`.
- **IBAN opcional y cifrado** (`iban_enc`, AES-256-GCM con `FIELD_ENCRYPTION_KEY`). Si la variable no existe en el servidor, el campo se rechaza (no se guarda en claro).
- **Adjuntos aplazados** (no existe `/files`), igual que las fotos de recetas.
- **Sin integraciones bancarias** (regla 7): todo manual. Sin IA (regla 5). Sin puntos ni marcadores (regla 9): los objetivos celebran, no puntúan.
- **La actividad familiar nunca lleva importes personales**: lo personal no deja rastro; las suscripciones familiares solo registran «ha añadido la suscripción X» sin importe.
- **Recurrencias**: el servidor no ejecuta tareas en segundo plano (hosting compartido). La app, al abrir, crea los movimientos vencidos de las reglas `auto_create` (idempotente por regla + fecha) y avisa de los demás.
- **Avisos** de renovaciones y de presupuestos: notificaciones locales (ventana de 60) con texto genérico y sin importes si «ocultar importes» está activo.

## Hitos
- **4A** Cuentas de todos los tipos, categorías (con subcategorías), movimientos (gasto, ingreso, transferencia, ajuste). Tablas `fin_accounts`, `fin_categories`, `fin_transactions`. Pantalla «Mis finanzas» (lienzo `FinMobile`), cuentas, movimientos, alta rápida.
- **4B** `fin_recurring_rules`, `fin_budgets`, `fin_goals` + `fin_goal_contributions`.
- **4C** `fin_valuations`, patrimonio neto y evolución con Swift Charts; `subscriptions` + `subscription_price_history` (lienzo `SubsMobile`).
- **4D** Bloque de resumen en Inicio con ocultación de importes; creación rápida de gasto con selector Personal / Familia (en la fase 4 «Familia» queda para la fase 5).

Cada hito: contrato → esquema/migración → sync con **tests de privacidad** → `JadeCore` → pantallas con vacío/carga/error/sin conexión → simulador → commit local. Revisión de seguridad al cerrar. Push solo con permiso explícito.

## Desviaciones respecto a `DATA_MODEL.md`
- `fin_accounts.current_balance_cents` no existe (el saldo se calcula).
- `fin_transactions.adjustment_sign` (nuevo): un ajuste puede sumar o restar.
- `fin_recurring_rules` usa columnas propias en lugar de `template JSON`, para validarlas con Zod.
- `fin_goals.color` (nuevo). Las aportaciones a un objetivo pueden ser negativas (retirada).
- IBAN cifrado (`iban_enc`) **aplazado**: no hay todavía utilidad de cifrado de campos en el servidor; se añade con Seguros/Documentos (fase 7) y no se guarda nunca en claro.
