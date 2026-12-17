# JadeHome — Modelo de datos

Este documento describe las tablas de MySQL. Los modelos de SwiftData de la app replican las mismas entidades (salvo las marcadas como «solo servidor»). Claude Code escribe el esquema de Drizzle y los `@Model` a partir de aquí.

## 1. Convenciones

### Columnas comunes (todas las tablas sincronizables)

| Columna | Tipo | Notas |
|---|---|---|
| `id` | `CHAR(36)` | UUID v7 generado en el dispositivo |
| `family_id` | `CHAR(36)` | Familia a la que pertenece |
| `owner_id` | `CHAR(36)` | Usuario que lo creó o al que pertenece |
| `scope` | `ENUM('personal','family')` | Ver `docs/PRIVACY.md` |
| `version` | `INT` | Empieza en 1, sube con cada cambio |
| `server_seq` | `BIGINT` | Cursor global de sync, indexado |
| `created_at` / `updated_at` | `DATETIME(3)` | UTC |
| `deleted_at` | `DATETIME(3) NULL` | Borrado lógico |

Cuando una tabla tiene `scope` fijo, se indica con **[siempre personal]** o **[siempre familiar]** y el servidor rechaza cualquier otro valor.

### Tipos

- **Dinero:** `BIGINT` en céntimos + `currency CHAR(3) DEFAULT 'EUR'`. Nunca `FLOAT`.
- **Cantidades de despensa y recetas:** `DECIMAL(12,3)` + `unit` (`ud`, `g`, `kg`, `ml`, `l`, `paquete`).
- **Fechas sin hora** (caducidad, cumpleaños): `DATE`. **Instantes:** `DATETIME(3)` en UTC.
- **Recurrencias:** `rrule VARCHAR(255)` en formato iCalendar RRULE (`FREQ=MONTHLY;BYMONTHDAY=5`).
- **Enumeraciones:** `ENUM` de MySQL. Los valores se escriben en inglés en el código y se traducen en la interfaz.
- **Campos cifrados:** sufijo `_enc`, `VARBINARY`, AES-256-GCM con la clave del servidor.
- **Países:** código ISO 3166-1 alfa-2 (`JP`, `CR`). Los datos de cada país (nombre, continente, parche) van incluidos en la app, no en la base de datos.

### Relaciones entre módulos

Para conectar módulos sin duplicar registros se usa una tabla genérica de enlaces:

**`entity_links`** — `from_entity`, `from_id`, `to_entity`, `to_id`, `relation` (`expense_of`, `document_of`, `task_of`, `product_of`, `related`).
Ejemplos: un gasto familiar enlazado a una mejora de la casa; una factura enlazada a un electrodoméstico; una tarea enlazada a un viaje.
Un enlace solo es visible si el usuario puede ver **los dos extremos**.

---

## 2. Núcleo

**`users`** (solo servidor, salvo el perfil) — `id`, `email` (único), `password_hash`, `display_name`, `avatar_attachment_id`, `birthday DATE NULL`, `failed_logins`, `locked_until`, `created_at`.

**`families`** — `id`, `name` («Casa de Sergio y Helena»), `created_by`.

**`family_members`** — `family_id`, `user_id`, `role` (`owner`, `member`), `color` (para identificar quién hizo qué), `joined_at`.

**`invitations`** (solo servidor) — `id`, `family_id`, `code_hash`, `expires_at`, `used_by NULL`, `used_at NULL`.

**`refresh_tokens`** (solo servidor) — `id`, `user_id`, `device_name`, `token_hash`, `expires_at`, `revoked_at`, `last_used_at`.

**`sync_sequence`** (solo servidor) — `seq BIGINT AUTO_INCREMENT`. Solo sirve para obtener el siguiente `server_seq`.

**`user_settings`** [siempre personal] — `hide_amounts`, `appearance` (`system`, `light`, `dark`), `lock_after_minutes`, `home_blocks JSON` (orden y visibilidad de bloques de Inicio), `active_modules JSON`, `quick_actions JSON`, `notification_prefs JSON`.

**`attachments`** — `kind` (`image`, `pdf`, `other`), `mime`, `size_bytes`, `storage_key` (solo servidor), `is_encrypted`, `width`, `height`, `thumbnail_attachment_id NULL`, `original_name`. Hereda el `scope` del registro al que pertenece.

**`tags`** — `name`, `color`. **`taggings`** — `tag_id`, `entity`, `entity_id`.

**`activity_events`** [siempre familiar, solo lo escribe el servidor] — `actor_id`, `action` (`created`, `completed`, `bought`, …), `entity`, `entity_id`, `summary` (texto ya redactado, sin datos personales). Ver las reglas en `docs/PRIVACY.md`.

**`inbox_items`** [siempre personal] — `kind` (`link`, `image`, `note`, `file`), `url`, `text`, `attachment_id`, `processed_at`, `moved_to_entity`, `moved_to_id`.

---

## 3. Finanzas personales

Las tablas `fin_*` son compartidas con las finanzas familiares (§4) y se distinguen por `scope`. En este apartado, todo es `scope = personal` salvo que se indique otra cosa.

**`fin_accounts`** — `name`, `type` (`checking`, `cash`, `savings`, `investment`, `fund`, `deposit`, `loan`, `debt`, `other_asset`), `institution`, `iban_enc NULL`, `opening_balance_cents`, `current_balance_cents` (calculado), `is_liability`, `include_in_net_worth`, `archived`, `color`, `icon`.

**`fin_categories`** — `name`, `parent_id NULL`, `kind` (`income`, `expense`), `color`, `icon`, `is_system`.
Las categorías personales y familiares son tablas de datos distintas por ámbito: las familiares usan `scope = family`.

**`fin_transactions`** — `account_id`, `type` (`income`, `expense`, `transfer`, `adjustment`, `family_contribution`), `amount_cents` (positivo; el signo lo da `type`), `date DATE`, `category_id`, `description`, `notes`, `transfer_account_id NULL`, `recurring_rule_id NULL`, `family_contribution_id NULL`, `is_pending`.

**`fin_recurring_rules`** — `template JSON` (cuenta, importe, categoría, descripción), `rrule`, `next_date`, `auto_create` (crea el movimiento o solo avisa), `end_date NULL`.

**`fin_budgets`** — `period` (`monthly`, `yearly`), `category_id`, `amount_cents`, `starts_on`, `rollover`.

**`fin_goals`** — `name`, `target_cents`, `target_date NULL`, `icon`, `image_attachment_id`, `linked_account_id NULL`, `status` (`active`, `achieved`, `archived`), `achieved_at`.
**`fin_goal_contributions`** — `goal_id`, `amount_cents`, `date`, `transaction_id NULL`.

**`fin_valuations`** — `account_id`, `date`, `value_cents`. Para inversiones, fondos y activos cuyo valor cambia sin movimientos.

**`subscriptions`** — `name`, `amount_cents`, `billing_cycle` (`weekly`, `monthly`, `quarterly`, `yearly`), `next_renewal DATE`, `payment_account_id`, `payment_method_label`, `category_id`, `status` (`active`, `trial`, `paused`, `cancelled`), `trial_ends_on NULL`, `manage_url`, `remind_days_before`, `notes`.
Las suscripciones pueden ser `personal` o `family`; por eso esta tabla **sí admite los dos ámbitos**.
**`subscription_price_history`** — `subscription_id`, `amount_cents`, `effective_from`.

---

## 4. Finanzas familiares [siempre familiar]

Usan `fin_accounts`, `fin_categories`, `fin_transactions`, `fin_budgets`, `fin_goals` y `fin_recurring_rules` con `scope = family`. Además:

**`fam_contributions`** — `amount_cents`, `date`, `to_account_id` (cuenta común), `notes`. Quién aporta es el `owner_id`; solo esa persona puede editarla o borrarla.
Si quien aporta registra también la salida en su cuenta personal, esa transacción personal guarda `family_contribution_id`. **El registro familiar nunca guarda de qué cuenta personal salió el dinero.**

**No hay reparto de gastos, liquidaciones ni «quién debe a quién»** (decisión de Sergio, 2026-12-17): no existen `fam_split_rules`, `fam_expense_splits` ni `fam_settlements`.

**`fam_liabilities_meta`** — datos extra de hipotecas y préstamos comunes: `account_id`, `principal_cents`, `interest_rate_bp` (puntos básicos), `term_months`, `start_date`, `monthly_payment_cents`, `lender`.

**`fam_insurances`** — `type` (`home`, `life`, `car`, `health`, `pet`, `travel`, `other`), `provider`, `premium_cents`, `billing_cycle`, `renewal_date`, `coverage_notes`, `document_attachment_id`.

**`fam_utilities`** — `type` (`electricity`, `water`, `gas`, `internet`, `phone`, `community`, `other`), `provider`, `avg_amount_cents`, `billing_cycle`.

El saldo de una cuenta común es su saldo inicial, sus movimientos y las aportaciones recibidas, **sin leer nunca finanzas personales**. El número de póliza y la referencia de contrato se añadirán cuando exista el cifrado de campos.

---

## 5. Deseos, regalos y planes

**`wishes`** [siempre familiar] — `owner_id` (de quién es el deseo), `type` (`product`, `experience`), `name`, `url`, `approx_price_cents`, `size`, `color`, `variant`, `category`, `priority` (`low`, `medium`, `high`), `description`, `added_on`.
**`wish_images`** — `wish_id`, `attachment_id`, `position`. Viaja por sync; `attachments` no (el binario va por `/files`). La app pone una foto por deseo. Miniaturas y medidas, sin implementar.

**`gift_reservations`** [siempre personal del que regala] — `wish_id`, `giver_id` (= `owner_id`), `status` (`reserved`, `bought`, `wrapped`, `delivered`), `real_price_cents`, `bought_on`, `deliver_on DATE`, `private_notes`, `occasion` (`birthday`, `anniversary`, `christmas`, `just_because`, `other`).
**Reglas especiales en `docs/PRIVACY.md` §4.** El deseo no se modifica nunca al reservarlo.

**`plans`** [siempre familiar] — `title`, `category` (`restaurants`, `food`, `cinema`, `series`, `culture`, `nature`, `adventure`, `sport`, `diving`, `getaway`, `wellness`, `experience`, `at_home`), `description`, `location_name`, `lat`, `lng`, `url`, `budget_cents`, `duration_minutes`, `seasons JSON`, `status` (`pending`, `done`), `done_on`, `rating`.
**`plan_images`** — `plan_id`, `attachment_id`.
**`plan_favorites`** — `plan_id`, `user_id`. Visible para los dos: sirve para las coincidencias.
**`plan_collections`** — `name`, `icon`. **`plan_collection_items`** — `collection_id`, `plan_id`.

---

## 6. Compra, despensa y cocina [siempre familiar]

**`products`** (catálogo común) — `name`, `brand`, `barcode`, `category`, `default_unit`, `tracking` (`exact`, `simple`), `min_quantity`, `usual_price_cents`, `image_attachment_id`, `default_location_id`, `auto_restock` (bool).

**`stores`** — `name`, `color`, `category_order JSON` (orden de pasillos).

**`shopping_lists`** — `name`, `store_id NULL`, `status` (`active`, `archived`), `archived_at`.
**`shopping_items`** — `list_id`, `product_id NULL`, `name` (si no hay producto), `quantity`, `unit`, `category`, `notes`, `price_cents NULL`, `added_by`, `checked_by NULL`, `checked_at NULL`, `position`.

**`purchases`** — `list_id`, `store_id`, `date`, `total_cents`, `paid_scope` (`family`, `personal`), `transaction_id NULL`, `receipt_attachment_id NULL`.
El enlace a una transacción personal solo lo ve quien pagó.

**`pantry_locations`** — `name` (`Despensa`, `Frigorífico`, `Congelador`, `Limpieza`, `Higiene`, `Jade`, personalizadas), `icon`, `position`.
**`pantry_items`** — `product_id`, `location_id`, `quantity NULL` (seguimiento exacto), `level NULL` (`available`, `low`, `out`) (seguimiento simple), `unit`, `purchased_on`, `expires_on NULL`.
**`pantry_movements`** — `pantry_item_id`, `delta`, `reason` (`purchase`, `consumed`, `cooked`, `expired`, `correction`), `ref_entity`, `ref_id`, `by_user`.

Regla de reposición: cuando un `pantry_item` llega a `out` o baja de `min_quantity` y el producto tiene `auto_restock`, el servicio añade un `shopping_item` a la lista activa (sin duplicar si ya está).

**`recipes`** — `name`, `servings`, `prep_minutes`, `cook_minutes`, `difficulty` (`easy`, `medium`, `hard`), `categories JSON`, `source`, `rating`, `is_favorite`, `cover_attachment_id`.
**`recipe_ingredients`** — `recipe_id`, `product_id NULL`, `name`, `quantity`, `unit`, `optional`, `position`.
**`recipe_steps`** — `recipe_id`, `position`, `text`, `timer_seconds NULL`.
**`recipe_images`** — `recipe_id`, `attachment_id`.

**`meal_slots`** — `name` (`Desayuno`, `Comida`, `Cena`, personalizados), `position`, `enabled`.
**`meal_plan_entries`** — `date`, `slot_id`, `recipe_id NULL`, `free_text NULL`, `servings`, `cooked_at NULL`.

Comandos atómicos (ver `docs/ARCHITECTURE.md` §4.3):
- `confirm_purchase`: marca productos, crea `purchases`, suma a despensa y crea el gasto (familiar o personal).
- `cook_meal`: marca la comida como cocinada y descuenta ingredientes con las cantidades corregidas.
- `generate_shopping_from_plan`: añade a la lista lo que falta para el menú de la semana.

---

## 7. Casa, tareas y Jade

**`rooms`** [siempre familiar] — `name`, `type` (`living`, `kitchen`, `bedroom`, `bathroom`, `terrace`, `office`, `garage`, `storage`, `general`, `custom`), `area_m2`, `measurements JSON`, `notes`, `cover_attachment_id`.
**`room_images`** — `room_id`, `attachment_id`, `kind` (`current`, `inspiration`, `plan`).

**`home_items`** (bienes y electrodomésticos) [siempre familiar] — `name`, `room_id`, `brand`, `model`, `serial_enc`, `purchased_on`, `price_cents`, `warranty_until`, `manual_attachment_id`, `invoice_attachment_id`, `next_service_on`.

**`contacts`** [ambos ámbitos] — `name`, `role` (`plumber`, `electrician`, `vet`, `builder`, `other`), `phone`, `email`, `notes`.

**`comparisons`** [siempre familiar] — `title`, `project_id NULL`, `room_id NULL`, `status` (`open`, `decided`), `chosen_option_id NULL`.
**`comparison_options`** — `comparison_id`, `name`, `price_cents`, `supplier`, `url`, `dimensions`, `specs JSON`, `pros JSON`, `cons JSON`, `image_attachment_id`.
**`comparison_votes`** — `option_id`, `user_id`, `is_favorite`.

**`task_lists`** — `name`, `icon`, `scope`.
**`tasks`** [ambos ámbitos] — `list_id NULL`, `parent_id NULL` (subtareas), `title`, `notes`, `assignment` (`unassigned`, `assigned`, `shared`, `rotating`), `assignee_id NULL`, `rotation JSON NULL` (orden de turnos), `priority` (`none`, `low`, `medium`, `high`), `due_date NULL`, `due_time NULL`, `rrule NULL`, `room_id NULL`, `project_id NULL`, `completed_at NULL`, `completed_by NULL`.
**`task_completions`** — `task_id`, `completed_by`, `completed_at`. Historial de tareas recurrentes; el turno siguiente se calcula aquí.

**`pets`** [siempre familiar] — `name` («Jade»), `species`, `breed`, `sex`, `birth_date`, `microchip_enc`, `photo_attachment_id`, `vet_contact_id`, `food_notes`, `insurance_id NULL`, `notes`.
**`pet_events`** — `pet_id`, `type` (`fed`, `medication`, `care`, `vaccine`, `deworming`, `vet_visit`, `weight`, `note`), `occurred_at`, `performed_by`, `value DECIMAL NULL` (peso en kg), `details`, `next_due_on NULL`, `attachment_id NULL`.
**`pet_schedules`** — `pet_id`, `type`, `name` (p. ej. «Pienso noche», «Milbemax»), `rrule`, `time_of_day`, `dose`, `active`.
La pantalla de Jade muestra la última acción de cada tipo con quién y cuándo, a partir de `pet_events`.

---

## 8. Viajes y pasaporte [siempre familiar, con preferencias por persona]

**`trips`** — `title`, `status` (`idea`, `planning`, `booked`, `ongoing`, `done`), `start_date`, `end_date`, `cover_attachment_id`, `budget_cents`, `notes`.
Participantes y países van dentro de `trips` (`participant_ids JSON`, `country_codes JSON`), sin tablas puente: así un viaje se sincroniza de una pieza. Las regiones visitadas quedan pendientes.
**`itinerary_items`** — `trip_id`, `date`, `time NULL`, `title`, `kind` (`activity`, `transfer`, `meal`, `free`), `location_name`, `lat`, `lng`, `notes`, `position`.
**`bookings`** — `trip_id`, `type` (`flight`, `hotel`, `car`, `train`, `ferry`, `activity`, `insurance`, `transfer`), `provider`, `locator_enc`, `starts_at`, `ends_at`, `from_place`, `to_place`, `cost_cents`, `paid`, `attachment_id`, `notes`.
**`packing_items`** — `trip_id`, `name`, `assignee_id NULL` (nulo = los dos), `packed`. Las plantillas (`packing_lists`) quedan pendientes.

En `bookings` hay además `confirmed`, y `starts_at`/`ends_at` son la hora local del lugar (`AAAA-MM-DDTHH:mm`). Sin adjuntos ni portada todavía. `entity_links` solo admite hoy gastos comunes de un viaje (`fin_transactions` → `trips`, `expense_of`).
**`trip_experiences`** — `trip_id`, `title`, `achievement_key NULL`, `done`.

**`country_visits`** — `country_code`, `user_ids JSON` (quién lo visitó; dos ids = juntos), `first_visit_on`, `source` (`trip`, `manual`).
Permite registrar países visitados antes de usar la app. `country_code` es ISO 3166-1 alfa-2, más `GB-SCT` (Escocia tiene parche propio). Si dos iPhone apuntan el mismo país sin conexión, la app funde los registros.

**`patches`** — `country_code`, `physical_status` (`have`, `pending`), `obtained_on NULL`, `photo_attachment_id NULL`, `notes`.
El estado digital (desbloqueado, pendiente, deseado, próximo destino) se **calcula** a partir de `country_visits`, `trips` y `dream_destinations`; no se guarda.

**`achievement_unlocks`** — `achievement_key`, `unlocked_on`, `trip_id NULL`, `confirmed_by JSON`.
Las definiciones de logros (`first_continent`, `ten_countries_together`, `big_five`, `aurora`, `whale_shark`, `altitude_4000`, `desert_night`, …) viven en la app. Los automáticos se calculan; los manuales los confirma alguien.

**`dream_destinations`** — `country_code`, `region NULL`, `priority`, `seasons JSON`, `budget_cents`, `notes`.
**`dream_destination_prefs`** — `dream_destination_id`, `user_id`, `interest` (`love`, `like`, `maybe`). Las coincidencias salen de aquí.

---

## 9. Archivo, recordatorios y proyectos

**`documents`** [ambos ámbitos] — `name`, `category` (`housing`, `mortgage`, `contracts`, `insurance`, `vehicles`, `identity`, `passports`, `invoices`, `warranties`, `pets`, `travel`, `other`), `issuer`, `issued_on`, `expires_on NULL`, `is_sensitive`, `notes`.
**`document_files`** — `document_id`, `attachment_id`, `position`, `version`.
Los documentos de identidad y pasaportes se crean con `is_sensitive = true` por defecto.

**`reminders`** [`personal`, `family` o secreto] — `title`, `notes`, `remind_at` o `remind_on`, `rrule NULL`, `is_secret` (solo con `scope = personal`), `source_entity NULL`, `source_id NULL`, `done_at NULL`, `snoozed_until NULL`.
Los avisos derivados (renovaciones, caducidades, vacunas, garantías, reservas, cumpleaños) **no se guardan**: el programador de la app los calcula desde su módulo. Solo se guardan los recordatorios manuales y los ajustes de un aviso derivado (por ejemplo, cambiar la antelación).

**`projects`** [siempre familiar] — `title`, `type` (`home_improvement`, `vehicle`, `trip`, `saving`, `room`, `celebration`, `custom`), `description`, `cover_attachment_id`, `status` (`idea`, `planned`, `in_progress`, `paused`, `done`), `priority`, `target_date`, `budget_cents`, `estimated_cost_cents`, `final_cost_cents`, `room_id NULL`, `trip_id NULL`, `goal_id NULL`, `owner_ids JSON`, `depends_on JSON`.
El gasto real se calcula sumando transacciones familiares enlazadas por `entity_links`.
**`project_milestones`** — `project_id`, `title`, `due_on`, `done_on`, `position`.
**`project_decisions`** — `project_id`, `title`, `status` (`open`, `decided`), `decision`, `decided_on`, `comparison_id NULL`.
**`project_links`** — `project_id`, `title`, `url`.

---

## 10. Índices mínimos

- `(family_id, server_seq)` en todas las tablas sincronizables.
- `(owner_id, scope)` en las tablas con ámbito variable.
- `products(barcode)`, `users(email)`, `fin_transactions(account_id, date)`, `pantry_items(expires_on)`, `entity_links(from_entity, from_id)` y `(to_entity, to_id)`.

## 11. Tamaño

Con dos usuarios, la base de datos no debería pasar de unas decenas de MB en años. Las fotos y PDF van en disco, no en MySQL, así que el límite de 3 GB por base de datos de Hostinger no es un problema.
