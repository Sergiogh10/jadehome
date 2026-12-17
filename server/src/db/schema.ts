import { sql } from "drizzle-orm";
import {
  bigint,
  boolean,
  char,
  customType,
  date,
  datetime,
  decimal,
  index,
  int,
  json,
  mysqlEnum,
  mysqlTable,
  primaryKey,
  varchar,
} from "drizzle-orm/mysql-core";

// Esquema de la Fase 1 (docs/DATA_MODEL.md). Fechas en UTC con milisegundos.
const fecha = (nombre: string) => datetime(nombre, { mode: "date", fsp: 3 });
const uuid = (nombre: string) => char(nombre, { length: 36 });

/** Columnas comunes de toda tabla sincronizable (DATA_MODEL §1). */
const sincronizable = () => ({
  id: uuid("id").primaryKey(),
  familyId: uuid("family_id").notNull(),
  ownerId: uuid("owner_id").notNull(),
  version: int("version").notNull().default(1),
  serverSeq: bigint("server_seq", { mode: "number" }).notNull(),
  createdAt: fecha("created_at").notNull(),
  updatedAt: fecha("updated_at").notNull(),
  deletedAt: fecha("deleted_at"),
});

export const users = mysqlTable("users", {
  id: uuid("id").primaryKey(),
  email: varchar("email", { length: 254 }).notNull().unique(),
  passwordHash: varchar("password_hash", { length: 255 }).notNull(),
  recoveryCodeHash: varchar("recovery_code_hash", { length: 255 }),
  displayName: varchar("display_name", { length: 60 }).notNull(),
  birthday: date("birthday", { mode: "string" }),
  failedLogins: int("failed_logins").notNull().default(0),
  lockedUntil: fecha("locked_until"),
  createdAt: fecha("created_at").notNull(),
});

export const families = mysqlTable("families", {
  id: uuid("id").primaryKey(),
  name: varchar("name", { length: 120 }).notNull(),
  createdBy: uuid("created_by").notNull(),
  createdAt: fecha("created_at").notNull(),
});

export const familyMembers = mysqlTable(
  "family_members",
  {
    familyId: uuid("family_id").notNull(),
    userId: uuid("user_id").notNull(),
    role: mysqlEnum("role", ["owner", "member"]).notNull(),
    color: varchar("color", { length: 9 }).notNull(),
    joinedAt: fecha("joined_at").notNull(),
  },
  (t) => [primaryKey({ columns: [t.familyId, t.userId] }), index("family_members_user").on(t.userId)],
);

export const invitations = mysqlTable(
  "invitations",
  {
    id: uuid("id").primaryKey(),
    familyId: uuid("family_id").notNull(),
    createdBy: uuid("created_by").notNull(),
    codeHash: char("code_hash", { length: 64 }).notNull(),
    expiresAt: fecha("expires_at").notNull(),
    usedBy: uuid("used_by"),
    usedAt: fecha("used_at"),
  },
  (t) => [index("invitations_code").on(t.codeHash)],
);

export const refreshTokens = mysqlTable(
  "refresh_tokens",
  {
    id: uuid("id").primaryKey(),
    /** Estable entre rotaciones: identifica el dispositivo/sesión. */
    sessionId: uuid("session_id").notNull(),
    userId: uuid("user_id").notNull(),
    deviceName: varchar("device_name", { length: 80 }).notNull(),
    tokenHash: char("token_hash", { length: 64 }).notNull(),
    createdAt: fecha("created_at").notNull(),
    expiresAt: fecha("expires_at").notNull(),
    revokedAt: fecha("revoked_at"),
    lastUsedAt: fecha("last_used_at").notNull(),
  },
  (t) => [index("refresh_tokens_hash").on(t.tokenHash), index("refresh_tokens_user").on(t.userId), index("refresh_tokens_session").on(t.sessionId)],
);

/** Solo sirve para obtener el siguiente `server_seq` dentro de la transacción. */
export const syncSequence = mysqlTable("sync_sequence", {
  seq: bigint("seq", { mode: "number" }).primaryKey().autoincrement(),
});

/** Registros que un usuario deja de poder ver (p. ej. pasan de familiar a personal del otro). */
export const syncRevocations = mysqlTable(
  "sync_revocations",
  {
    id: uuid("id").primaryKey(),
    familyId: uuid("family_id").notNull(),
    userId: uuid("user_id").notNull(),
    entity: varchar("entity", { length: 40 }).notNull(),
    entityId: uuid("entity_id").notNull(),
    serverSeq: bigint("server_seq", { mode: "number" }).notNull(),
  },
  (t) => [index("sync_revocations_user_seq").on(t.userId, t.serverSeq)],
);

export const tags = mysqlTable(
  "tags",
  {
    ...sincronizable(),
    scope: mysqlEnum("scope", ["personal", "family"]).notNull(),
    name: varchar("name", { length: 80 }).notNull(),
    color: varchar("color", { length: 16 }).notNull(),
  },
  (t) => [index("tags_family_seq").on(t.familyId, t.serverSeq), index("tags_owner_scope").on(t.ownerId, t.scope)],
);

/** Solo lo escribe el servidor y solo de registros familiares (docs/PRIVACY.md §5). */
export const activityEvents = mysqlTable(
  "activity_events",
  {
    id: uuid("id").primaryKey(),
    familyId: uuid("family_id").notNull(),
    actorId: uuid("actor_id").notNull(),
    action: varchar("action", { length: 40 }).notNull(),
    entity: varchar("entity", { length: 40 }).notNull(),
    entityId: uuid("entity_id").notNull(),
    summary: varchar("summary", { length: 255 }).notNull(),
    serverSeq: bigint("server_seq", { mode: "number" }).notNull(),
    createdAt: fecha("created_at").notNull().default(sql`CURRENT_TIMESTAMP(3)`),
  },
  (t) => [index("activity_family_seq").on(t.familyId, t.serverSeq)],
);

// ---------------------------------------------------------------------------------------------
// Fase 2 — Lo de cada día. Compra y despensa son SIEMPRE familiares (docs/DATA_MODEL.md §6): la columna
// `scope` existe para que el filtro de ámbito sea el mismo en todas las tablas, pero su valor es fijo.
// ---------------------------------------------------------------------------------------------
const ambitoFamiliar = () => mysqlEnum("scope", ["personal", "family"]).notNull().default("family");

export const stores = mysqlTable(
  "stores",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    name: varchar("name", { length: 80 }).notNull(),
    color: varchar("color", { length: 16 }).notNull(),
    /** Orden de categorías = orden de pasillos de ese supermercado. */
    categoryOrder: json("category_order").$type<string[]>().notNull(),
  },
  (t) => [index("stores_family_seq").on(t.familyId, t.serverSeq)],
);

export const products = mysqlTable(
  "products",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    name: varchar("name", { length: 120 }).notNull(),
    brand: varchar("brand", { length: 80 }),
    barcode: varchar("barcode", { length: 32 }),
    category: varchar("category", { length: 40 }),
    defaultUnit: varchar("default_unit", { length: 16 }),
    tracking: mysqlEnum("tracking", ["exact", "simple"]).notNull().default("simple"),
    minQuantity: decimal("min_quantity", { precision: 12, scale: 3, mode: "number" }),
    usualPriceCents: bigint("usual_price_cents", { mode: "number" }),
    defaultLocationId: uuid("default_location_id"),
    autoRestock: boolean("auto_restock").notNull().default(false),
  },
  (t) => [index("products_family_seq").on(t.familyId, t.serverSeq), index("products_barcode").on(t.familyId, t.barcode)],
);

export const shoppingLists = mysqlTable(
  "shopping_lists",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    name: varchar("name", { length: 80 }).notNull(),
    storeId: uuid("store_id"),
    status: mysqlEnum("status", ["active", "archived"]).notNull().default("active"),
    archivedAt: fecha("archived_at"),
  },
  (t) => [index("shopping_lists_family_seq").on(t.familyId, t.serverSeq)],
);

export const shoppingItems = mysqlTable(
  "shopping_items",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    listId: uuid("list_id").notNull(),
    productId: uuid("product_id"),
    name: varchar("name", { length: 120 }).notNull(),
    quantity: decimal("quantity", { precision: 12, scale: 3, mode: "number" }),
    unit: varchar("unit", { length: 16 }),
    category: varchar("category", { length: 40 }),
    notes: varchar("notes", { length: 255 }),
    priceCents: bigint("price_cents", { mode: "number" }),
    checkedBy: uuid("checked_by"),
    checkedAt: fecha("checked_at"),
    position: int("position").notNull().default(0),
  },
  (t) => [index("shopping_items_family_seq").on(t.familyId, t.serverSeq), index("shopping_items_list").on(t.listId)],
);

// Despensa (docs/DATA_MODEL.md §6). Siempre familiar.
export const pantryLocations = mysqlTable(
  "pantry_locations",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    name: varchar("name", { length: 60 }).notNull(),
    icon: varchar("icon", { length: 40 }).notNull(),
    position: int("position").notNull().default(0),
  },
  (t) => [index("pantry_locations_family_seq").on(t.familyId, t.serverSeq)],
);

export const pantryItems = mysqlTable(
  "pantry_items",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    productId: uuid("product_id").notNull(),
    locationId: uuid("location_id").notNull(),
    /** Seguimiento exacto: cantidad. Seguimiento simple: nulo y se usa `level`. */
    quantity: decimal("quantity", { precision: 12, scale: 3, mode: "number" }),
    level: mysqlEnum("level", ["available", "low", "out"]),
    unit: varchar("unit", { length: 16 }),
    purchasedOn: date("purchased_on", { mode: "string" }),
    expiresOn: date("expires_on", { mode: "string" }),
  },
  (t) => [
    index("pantry_items_family_seq").on(t.familyId, t.serverSeq),
    index("pantry_items_expires").on(t.familyId, t.expiresOn),
    index("pantry_items_product").on(t.familyId, t.productId),
  ],
);

/** Historial de cambios de cantidad. Solo se añade: nunca se edita. */
export const pantryMovements = mysqlTable(
  "pantry_movements",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    pantryItemId: uuid("pantry_item_id").notNull(),
    delta: decimal("delta", { precision: 12, scale: 3, mode: "number" }).notNull(),
    reason: mysqlEnum("reason", ["purchase", "consumed", "cooked", "expired", "correction"]).notNull(),
    refEntity: varchar("ref_entity", { length: 40 }),
    refId: uuid("ref_id"),
  },
  (t) => [index("pantry_movements_family_seq").on(t.familyId, t.serverSeq), index("pantry_movements_item").on(t.pantryItemId)],
);

/** Compras terminadas. La crea el servidor con `confirm_purchase`; la app solo las lee. */
export const purchases = mysqlTable(
  "purchases",
  {
    ...sincronizable(),
    /** Igual que `paid_scope`: si pagó una persona con su dinero, solo ella ve la compra. */
    scope: mysqlEnum("scope", ["personal", "family"]).notNull(),
    listId: uuid("list_id"),
    storeId: uuid("store_id"),
    date: date("date", { mode: "string" }).notNull(),
    totalCents: bigint("total_cents", { mode: "number" }).notNull(),
    itemCount: int("item_count").notNull().default(0),
  },
  (t) => [index("purchases_family_seq").on(t.familyId, t.serverSeq)],
);

// Casa y tareas (docs/DATA_MODEL.md §7).
export const rooms = mysqlTable(
  "rooms",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    name: varchar("name", { length: 60 }).notNull(),
    type: mysqlEnum("type", ["living", "kitchen", "bedroom", "bathroom", "terrace", "office", "garage", "storage", "general", "custom"]).notNull(),
  },
  (t) => [index("rooms_family_seq").on(t.familyId, t.serverSeq)],
);

export const taskLists = mysqlTable(
  "task_lists",
  {
    ...sincronizable(),
    scope: mysqlEnum("scope", ["personal", "family"]).notNull(),
    name: varchar("name", { length: 80 }).notNull(),
    icon: varchar("icon", { length: 40 }).notNull(),
  },
  (t) => [index("task_lists_family_seq").on(t.familyId, t.serverSeq), index("task_lists_owner_scope").on(t.ownerId, t.scope)],
);

export const tasks = mysqlTable(
  "tasks",
  {
    ...sincronizable(),
    scope: mysqlEnum("scope", ["personal", "family"]).notNull(),
    listId: uuid("list_id"),
    parentId: uuid("parent_id"),
    title: varchar("title", { length: 160 }).notNull(),
    notes: varchar("notes", { length: 1000 }),
    assignment: mysqlEnum("assignment", ["unassigned", "assigned", "shared", "rotating"]).notNull().default("unassigned"),
    assigneeId: uuid("assignee_id"),
    /** Orden de turnos: ids de integrantes. */
    rotation: json("rotation").$type<string[]>(),
    priority: mysqlEnum("priority", ["none", "low", "medium", "high"]).notNull().default("none"),
    dueDate: date("due_date", { mode: "string" }),
    dueTime: varchar("due_time", { length: 5 }),
    rrule: varchar("rrule", { length: 200 }),
    roomId: uuid("room_id"),
    completedAt: fecha("completed_at"),
    completedBy: uuid("completed_by"),
  },
  (t) => [
    index("tasks_family_seq").on(t.familyId, t.serverSeq),
    index("tasks_owner_scope").on(t.ownerId, t.scope),
    index("tasks_due").on(t.familyId, t.dueDate),
  ],
);

/** Historial de tareas recurrentes (y de las hechas una vez). Solo se añade. Hereda el ámbito de su tarea. */
export const taskCompletions = mysqlTable(
  "task_completions",
  {
    ...sincronizable(),
    scope: mysqlEnum("scope", ["personal", "family"]).notNull(),
    taskId: uuid("task_id").notNull(),
    taskTitle: varchar("task_title", { length: 160 }).notNull(),
    completedBy: uuid("completed_by").notNull(),
    completedAt: fecha("completed_at").notNull(),
  },
  (t) => [index("task_completions_family_seq").on(t.familyId, t.serverSeq), index("task_completions_task").on(t.taskId)],
);

// Jade (docs/DATA_MODEL.md §8). Siempre familiar. Sin microchip, foto ni seguro hasta que existan Documentos y Seguros.
export const pets = mysqlTable(
  "pets",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    name: varchar("name", { length: 60 }).notNull(),
    species: mysqlEnum("species", ["cat", "dog", "other"]).notNull(),
    breed: varchar("breed", { length: 80 }),
    sex: mysqlEnum("sex", ["female", "male", "unknown"]).notNull().default("unknown"),
    birthDate: date("birth_date", { mode: "string" }),
    foodNotes: varchar("food_notes", { length: 500 }),
    notes: varchar("notes", { length: 1000 }),
  },
  (t) => [index("pets_family_seq").on(t.familyId, t.serverSeq)],
);

export const petEvents = mysqlTable(
  "pet_events",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    petId: uuid("pet_id").notNull(),
    type: mysqlEnum("type", ["fed", "medication", "care", "vaccine", "deworming", "vet_visit", "weight", "note"]).notNull(),
    occurredAt: fecha("occurred_at").notNull(),
    performedBy: uuid("performed_by").notNull(),
    /** Peso en kg (solo `weight`). */
    value: decimal("value", { precision: 6, scale: 2, mode: "number" }),
    details: varchar("details", { length: 500 }),
    nextDueOn: date("next_due_on", { mode: "string" }),
  },
  (t) => [index("pet_events_family_seq").on(t.familyId, t.serverSeq), index("pet_events_pet_type").on(t.petId, t.type, t.occurredAt)],
);

export const petSchedules = mysqlTable(
  "pet_schedules",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    petId: uuid("pet_id").notNull(),
    type: mysqlEnum("type", ["fed", "medication", "care", "vaccine", "deworming", "vet_visit", "weight", "note"]).notNull(),
    name: varchar("name", { length: 80 }).notNull(),
    rrule: varchar("rrule", { length: 200 }).notNull(),
    timeOfDay: varchar("time_of_day", { length: 5 }),
    dose: varchar("dose", { length: 80 }),
    active: boolean("active").notNull().default(true),
  },
  (t) => [index("pet_schedules_family_seq").on(t.familyId, t.serverSeq)],
);

// Cocina (docs/DATA_MODEL.md §6). Siempre familiar. Sin fotos hasta que exista /files (docs/PHASE3_PLAN.md).
export const recipes = mysqlTable(
  "recipes",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    name: varchar("name", { length: 120 }).notNull(),
    servings: int("servings").notNull(),
    prepMinutes: int("prep_minutes"),
    cookMinutes: int("cook_minutes"),
    difficulty: mysqlEnum("difficulty", ["easy", "medium", "hard"]).notNull().default("easy"),
    categories: json("categories").$type<string[]>(),
    source: varchar("source", { length: 160 }),
    rating: int("rating"),
    isFavorite: boolean("is_favorite").notNull().default(false),
  },
  (t) => [index("recipes_family_seq").on(t.familyId, t.serverSeq)],
);

export const recipeIngredients = mysqlTable(
  "recipe_ingredients",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    recipeId: uuid("recipe_id").notNull(),
    productId: uuid("product_id"),
    name: varchar("name", { length: 120 }).notNull(),
    quantity: decimal("quantity", { precision: 12, scale: 3, mode: "number" }),
    unit: varchar("unit", { length: 16 }),
    optional: boolean("optional").notNull().default(false),
    position: int("position").notNull().default(0),
  },
  (t) => [index("recipe_ingredients_family_seq").on(t.familyId, t.serverSeq), index("recipe_ingredients_recipe").on(t.recipeId)],
);

export const recipeSteps = mysqlTable(
  "recipe_steps",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    recipeId: uuid("recipe_id").notNull(),
    position: int("position").notNull().default(0),
    text: varchar("text", { length: 1000 }).notNull(),
    timerSeconds: int("timer_seconds"),
  },
  (t) => [index("recipe_steps_family_seq").on(t.familyId, t.serverSeq), index("recipe_steps_recipe").on(t.recipeId)],
);

export const mealSlots = mysqlTable(
  "meal_slots",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    name: varchar("name", { length: 40 }).notNull(),
    position: int("position").notNull().default(0),
    enabled: boolean("enabled").notNull().default(true),
  },
  (t) => [index("meal_slots_family_seq").on(t.familyId, t.serverSeq)],
);

export const mealPlanEntries = mysqlTable(
  "meal_plan_entries",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    date: date("date", { mode: "string" }).notNull(),
    slotId: uuid("slot_id").notNull(),
    recipeId: uuid("recipe_id"),
    freeText: varchar("free_text", { length: 160 }),
    servings: int("servings").notNull(),
    cookedAt: fecha("cooked_at"),
  },
  (t) => [index("meal_plan_family_seq").on(t.familyId, t.serverSeq), index("meal_plan_date").on(t.familyId, t.date)],
);

// ---------------------------------------------------------------------------------------------
// Fase 4A — Finanzas (docs/DATA_MODEL.md §3, docs/PHASE4_PLAN.md). `scope` lo elige cada registro;
// en la fase 4 la app solo crea personales. El saldo NO se guarda: se calcula en el cliente.
// ---------------------------------------------------------------------------------------------
const ambitoElegible = () => mysqlEnum("scope", ["personal", "family"]).notNull();
const centimos = (nombre: string) => bigint(nombre, { mode: "number" });

export const finAccounts = mysqlTable(
  "fin_accounts",
  {
    ...sincronizable(),
    scope: ambitoElegible(),
    name: varchar("name", { length: 80 }).notNull(),
    type: mysqlEnum("type", ["checking", "cash", "savings", "investment", "fund", "deposit", "loan", "debt", "other_asset"]).notNull(),
    institution: varchar("institution", { length: 80 }),
    openingBalanceCents: centimos("opening_balance_cents").notNull(),
    isLiability: boolean("is_liability").notNull().default(false),
    includeInNetWorth: boolean("include_in_net_worth").notNull().default(true),
    archived: boolean("archived").notNull().default(false),
    color: varchar("color", { length: 16 }).notNull(),
    icon: varchar("icon", { length: 40 }).notNull(),
  },
  (t) => [index("fin_accounts_family_seq").on(t.familyId, t.serverSeq), index("fin_accounts_owner_scope").on(t.ownerId, t.scope)],
);

export const finCategories = mysqlTable(
  "fin_categories",
  {
    ...sincronizable(),
    scope: ambitoElegible(),
    name: varchar("name", { length: 60 }).notNull(),
    parentId: uuid("parent_id"),
    kind: mysqlEnum("kind", ["income", "expense"]).notNull(),
    color: varchar("color", { length: 16 }).notNull(),
    icon: varchar("icon", { length: 40 }).notNull(),
    isSystem: boolean("is_system").notNull().default(false),
  },
  (t) => [index("fin_categories_family_seq").on(t.familyId, t.serverSeq), index("fin_categories_owner_scope").on(t.ownerId, t.scope)],
);

export const finTransactions = mysqlTable(
  "fin_transactions",
  {
    ...sincronizable(),
    scope: ambitoElegible(),
    accountId: uuid("account_id").notNull(),
    type: mysqlEnum("type", ["income", "expense", "transfer", "adjustment", "family_contribution"]).notNull(),
    /** Siempre positivo; el signo lo da `type` (en un ajuste, `adjustmentSign`). */
    amountCents: centimos("amount_cents").notNull(),
    adjustmentSign: mysqlEnum("adjustment_sign", ["plus", "minus"]),
    date: date("date", { mode: "string" }).notNull(),
    categoryId: uuid("category_id"),
    description: varchar("description", { length: 160 }),
    notes: varchar("notes", { length: 1000 }),
    transferAccountId: uuid("transfer_account_id"),
    recurringRuleId: uuid("recurring_rule_id"),
    familyContributionId: uuid("family_contribution_id"),
    isPending: boolean("is_pending").notNull().default(false),
  },
  (t) => [
    index("fin_tx_family_seq").on(t.familyId, t.serverSeq),
    index("fin_tx_owner_scope").on(t.ownerId, t.scope),
    index("fin_tx_account_date").on(t.accountId, t.date),
  ],
);

// Fase 4B — Recurrentes, presupuestos y objetivos. Las recurrentes usan columnas propias (no JSON) para poder validarlas.
export const finRecurringRules = mysqlTable(
  "fin_recurring_rules",
  {
    ...sincronizable(),
    scope: ambitoElegible(),
    accountId: uuid("account_id").notNull(),
    type: mysqlEnum("type", ["income", "expense", "transfer"]).notNull(),
    amountCents: centimos("amount_cents").notNull(),
    categoryId: uuid("category_id"),
    transferAccountId: uuid("transfer_account_id"),
    description: varchar("description", { length: 160 }),
    rrule: varchar("rrule", { length: 200 }).notNull(),
    nextDate: date("next_date", { mode: "string" }).notNull(),
    autoCreate: boolean("auto_create").notNull().default(false),
    endDate: date("end_date", { mode: "string" }),
  },
  (t) => [index("fin_rules_family_seq").on(t.familyId, t.serverSeq), index("fin_rules_owner_scope").on(t.ownerId, t.scope)],
);

export const finBudgets = mysqlTable(
  "fin_budgets",
  {
    ...sincronizable(),
    scope: ambitoElegible(),
    period: mysqlEnum("period", ["monthly", "yearly"]).notNull(),
    categoryId: uuid("category_id").notNull(),
    amountCents: centimos("amount_cents").notNull(),
    startsOn: date("starts_on", { mode: "string" }).notNull(),
    rollover: boolean("rollover").notNull().default(false),
  },
  (t) => [index("fin_budgets_family_seq").on(t.familyId, t.serverSeq), index("fin_budgets_owner_scope").on(t.ownerId, t.scope)],
);

export const finGoals = mysqlTable(
  "fin_goals",
  {
    ...sincronizable(),
    scope: ambitoElegible(),
    name: varchar("name", { length: 80 }).notNull(),
    targetCents: centimos("target_cents").notNull(),
    targetDate: date("target_date", { mode: "string" }),
    icon: varchar("icon", { length: 40 }).notNull(),
    color: varchar("color", { length: 16 }).notNull(),
    linkedAccountId: uuid("linked_account_id"),
    status: mysqlEnum("status", ["active", "achieved", "archived"]).notNull().default("active"),
    achievedAt: fecha("achieved_at"),
  },
  (t) => [index("fin_goals_family_seq").on(t.familyId, t.serverSeq), index("fin_goals_owner_scope").on(t.ownerId, t.scope)],
);

export const finGoalContributions = mysqlTable(
  "fin_goal_contributions",
  {
    ...sincronizable(),
    scope: ambitoElegible(),
    goalId: uuid("goal_id").notNull(),
    /** Con signo: una retirada del objetivo es negativa. */
    amountCents: centimos("amount_cents").notNull(),
    date: date("date", { mode: "string" }).notNull(),
    transactionId: uuid("transaction_id"),
  },
  (t) => [index("fin_goal_contrib_family_seq").on(t.familyId, t.serverSeq), index("fin_goal_contrib_owner_scope").on(t.ownerId, t.scope)],
);

// Fase 4C — valoraciones de inversiones y suscripciones.
export const finValuations = mysqlTable(
  "fin_valuations",
  {
    ...sincronizable(),
    scope: ambitoElegible(),
    accountId: uuid("account_id").notNull(),
    date: date("date", { mode: "string" }).notNull(),
    valueCents: centimos("value_cents").notNull(),
  },
  (t) => [index("fin_valuations_family_seq").on(t.familyId, t.serverSeq), index("fin_valuations_owner_scope").on(t.ownerId, t.scope)],
);

export const subscriptions = mysqlTable(
  "subscriptions",
  {
    ...sincronizable(),
    scope: ambitoElegible(),
    name: varchar("name", { length: 80 }).notNull(),
    amountCents: centimos("amount_cents").notNull(),
    billingCycle: mysqlEnum("billing_cycle", ["weekly", "monthly", "quarterly", "yearly"]).notNull(),
    nextRenewal: date("next_renewal", { mode: "string" }).notNull(),
    paymentAccountId: uuid("payment_account_id"),
    paymentMethodLabel: varchar("payment_method_label", { length: 80 }),
    categoryId: uuid("category_id"),
    status: mysqlEnum("status", ["active", "trial", "paused", "cancelled"]).notNull(),
    trialEndsOn: date("trial_ends_on", { mode: "string" }),
    manageUrl: varchar("manage_url", { length: 300 }),
    remindDaysBefore: int("remind_days_before").notNull().default(3),
    notes: varchar("notes", { length: 500 }),
  },
  (t) => [index("subscriptions_family_seq").on(t.familyId, t.serverSeq), index("subscriptions_owner_scope").on(t.ownerId, t.scope)],
);

export const subscriptionPriceHistory = mysqlTable(
  "subscription_price_history",
  {
    ...sincronizable(),
    scope: ambitoElegible(),
    subscriptionId: uuid("subscription_id").notNull(),
    amountCents: centimos("amount_cents").notNull(),
    effectiveFrom: date("effective_from", { mode: "string" }).notNull(),
  },
  (t) => [index("sub_price_family_seq").on(t.familyId, t.serverSeq), index("sub_price_owner_scope").on(t.ownerId, t.scope)],
);

// Fase 5 — dinero común. Todo es familiar. No hay repartos ni deudas entre los integrantes (decisión de Sergio).
export const famContributions = mysqlTable(
  "fam_contributions",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    amountCents: centimos("amount_cents").notNull(),
    date: date("date", { mode: "string" }).notNull(),
    toAccountId: uuid("to_account_id").notNull(),
    notes: varchar("notes", { length: 500 }),
  },
  (t) => [index("fam_contrib_family_seq").on(t.familyId, t.serverSeq)],
);

export const famLiabilitiesMeta = mysqlTable(
  "fam_liabilities_meta",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    accountId: uuid("account_id").notNull(),
    principalCents: centimos("principal_cents").notNull(),
    interestRateBp: int("interest_rate_bp").notNull(),
    termMonths: int("term_months").notNull(),
    startDate: date("start_date", { mode: "string" }).notNull(),
    monthlyPaymentCents: centimos("monthly_payment_cents").notNull(),
    lender: varchar("lender", { length: 80 }),
  },
  (t) => [index("fam_liab_family_seq").on(t.familyId, t.serverSeq)],
);

export const famInsurances = mysqlTable(
  "fam_insurances",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    type: mysqlEnum("type", ["home", "life", "car", "health", "pet", "travel", "other"]).notNull(),
    provider: varchar("provider", { length: 80 }).notNull(),
    premiumCents: centimos("premium_cents").notNull(),
    billingCycle: mysqlEnum("billing_cycle", ["monthly", "bimonthly", "quarterly", "yearly"]).notNull(),
    renewalDate: date("renewal_date", { mode: "string" }),
    coverageNotes: varchar("coverage_notes", { length: 1000 }),
  },
  (t) => [index("fam_insurances_family_seq").on(t.familyId, t.serverSeq)],
);

export const famUtilities = mysqlTable(
  "fam_utilities",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    type: mysqlEnum("type", ["electricity", "water", "gas", "internet", "phone", "community", "other"]).notNull(),
    provider: varchar("provider", { length: 80 }).notNull(),
    avgAmountCents: centimos("avg_amount_cents").notNull(),
    billingCycle: mysqlEnum("billing_cycle", ["monthly", "bimonthly", "quarterly", "yearly"]).notNull(),
  },
  (t) => [index("fam_utilities_family_seq").on(t.familyId, t.serverSeq)],
);

// Fase 6 — deseos, regalos y planes. Las fotos (wish_images, plan_images) llegan con el módulo de archivos.
export const wishes = mysqlTable(
  "wishes",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    type: mysqlEnum("type", ["product", "experience"]).notNull(),
    name: varchar("name", { length: 120 }).notNull(),
    url: varchar("url", { length: 500 }),
    approxPriceCents: centimos("approx_price_cents"),
    size: varchar("size", { length: 40 }),
    color: varchar("color", { length: 40 }),
    variant: varchar("variant", { length: 80 }),
    category: varchar("category", { length: 40 }),
    priority: mysqlEnum("priority", ["low", "medium", "high"]).notNull(),
    description: varchar("description", { length: 1000 }),
    addedOn: date("added_on", { mode: "string" }).notNull(),
    obtained: boolean("obtained").notNull().default(false),
  },
  (t) => [index("wishes_family_seq").on(t.familyId, t.serverSeq)],
);

/** Regalos secretos: SIEMPRE personales de quien regala (docs/PRIVACY.md §4). */
export const giftReservations = mysqlTable(
  "gift_reservations",
  {
    ...sincronizable(),
    scope: mysqlEnum("scope", ["personal", "family"]).notNull().default("personal"),
    wishId: uuid("wish_id").notNull(),
    status: mysqlEnum("status", ["reserved", "bought", "wrapped", "delivered"]).notNull(),
    realPriceCents: centimos("real_price_cents"),
    boughtOn: date("bought_on", { mode: "string" }),
    deliverOn: date("deliver_on", { mode: "string" }),
    privateNotes: varchar("private_notes", { length: 1000 }),
    occasion: mysqlEnum("occasion", ["birthday", "anniversary", "christmas", "just_because", "other"]).notNull(),
  },
  (t) => [index("gift_res_owner_seq").on(t.ownerId, t.serverSeq), index("gift_res_family_seq").on(t.familyId, t.serverSeq)],
);

export const plans = mysqlTable(
  "plans",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    title: varchar("title", { length: 120 }).notNull(),
    category: mysqlEnum("category", ["restaurants", "food", "cinema", "series", "culture", "nature", "adventure", "sport", "diving", "getaway", "wellness", "experience", "at_home"]).notNull(),
    description: varchar("description", { length: 1000 }),
    locationName: varchar("location_name", { length: 120 }),
    url: varchar("url", { length: 500 }),
    budgetCents: centimos("budget_cents"),
    durationMinutes: int("duration_minutes"),
    seasons: json("seasons").$type<string[]>().notNull(),
    status: mysqlEnum("status", ["pending", "done"]).notNull().default("pending"),
    doneOn: date("done_on", { mode: "string" }),
    rating: int("rating"),
  },
  (t) => [index("plans_family_seq").on(t.familyId, t.serverSeq)],
);

export const planFavorites = mysqlTable(
  "plan_favorites",
  { ...sincronizable(), scope: ambitoFamiliar(), planId: uuid("plan_id").notNull() },
  (t) => [index("plan_fav_family_seq").on(t.familyId, t.serverSeq)],
);

export const planCollections = mysqlTable(
  "plan_collections",
  { ...sincronizable(), scope: ambitoFamiliar(), name: varchar("name", { length: 80 }).notNull(), icon: varchar("icon", { length: 40 }).notNull() },
  (t) => [index("plan_coll_family_seq").on(t.familyId, t.serverSeq)],
);

export const planCollectionItems = mysqlTable(
  "plan_collection_items",
  { ...sincronizable(), scope: ambitoFamiliar(), collectionId: uuid("collection_id").notNull(), planId: uuid("plan_id").notNull() },
  (t) => [index("plan_coll_items_family_seq").on(t.familyId, t.serverSeq)],
);

/** Fotos (docs/DATA_MODEL.md §2). No viaja por sync: la app solo conoce el id a través del registro que la usa. */
export const attachments = mysqlTable(
  "attachments",
  {
    id: uuid("id").primaryKey(),
    familyId: uuid("family_id").notNull(),
    ownerId: uuid("owner_id").notNull(),
    scope: mysqlEnum("scope", ["personal", "family"]).notNull(),
    mime: varchar("mime", { length: 60 }).notNull(),
    sizeBytes: int("size_bytes").notNull(),
    storageKey: varchar("storage_key", { length: 120 }).notNull(),
    createdAt: datetime("created_at", { fsp: 3 }).notNull(),
  },
  (t) => [index("attachments_family").on(t.familyId)],
);

export const wishImages = mysqlTable(
  "wish_images",
  { ...sincronizable(), scope: ambitoFamiliar(), wishId: uuid("wish_id").notNull(), attachmentId: uuid("attachment_id").notNull(), position: int("position").notNull() },
  (t) => [index("wish_images_family_seq").on(t.familyId, t.serverSeq)],
);

// Fase 7 — pasaporte (docs/DATA_MODEL.md §8). Los viajes llegan después.
export const countryVisits = mysqlTable(
  "country_visits",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    countryCode: varchar("country_code", { length: 6 }).notNull(),
    userIds: json("user_ids").$type<string[]>().notNull(),
    firstVisitOn: date("first_visit_on", { mode: "string" }),
    source: mysqlEnum("source", ["trip", "manual"]).notNull(),
  },
  (t) => [index("country_visits_family_seq").on(t.familyId, t.serverSeq)],
);

export const patches = mysqlTable(
  "patches",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    countryCode: varchar("country_code", { length: 6 }).notNull(),
    physicalStatus: mysqlEnum("physical_status", ["have", "pending"]).notNull(),
    obtainedOn: date("obtained_on", { mode: "string" }),
    notes: varchar("notes", { length: 500 }),
  },
  (t) => [index("patches_family_seq").on(t.familyId, t.serverSeq)],
);

export const achievementUnlocks = mysqlTable(
  "achievement_unlocks",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    achievementKey: varchar("achievement_key", { length: 60 }).notNull(),
    unlockedOn: date("unlocked_on", { mode: "string" }).notNull(),
    confirmedBy: json("confirmed_by").$type<string[]>().notNull(),
  },
  (t) => [index("achievement_family_seq").on(t.familyId, t.serverSeq)],
);

export const dreamDestinations = mysqlTable(
  "dream_destinations",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    countryCode: varchar("country_code", { length: 6 }).notNull(),
    region: varchar("region", { length: 120 }),
    priority: mysqlEnum("priority", ["low", "medium", "high"]).notNull(),
    seasons: json("seasons").$type<string[]>().notNull(),
    budgetCents: centimos("budget_cents"),
    notes: varchar("notes", { length: 1000 }),
  },
  (t) => [index("dream_dest_family_seq").on(t.familyId, t.serverSeq)],
);

export const dreamDestinationPrefs = mysqlTable(
  "dream_destination_prefs",
  { ...sincronizable(), scope: ambitoFamiliar(), destinationId: uuid("destination_id").notNull(), interest: mysqlEnum("interest", ["love", "like", "maybe"]).notNull() },
  (t) => [index("dream_prefs_family_seq").on(t.familyId, t.serverSeq)],
);

// Fase 7 — viajes (docs/DATA_MODEL.md §8). Las horas de reservas e itinerario son la hora local del lugar.
const cifrado = customType<{ data: Buffer }>({ dataType: () => "varbinary(512)" });

export const trips = mysqlTable(
  "trips",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    title: varchar("title", { length: 120 }).notNull(),
    status: mysqlEnum("status", ["idea", "planning", "booked", "ongoing", "done"]).notNull(),
    startDate: date("start_date", { mode: "string" }),
    endDate: date("end_date", { mode: "string" }),
    budgetCents: centimos("budget_cents"),
    participantIds: json("participant_ids").$type<string[]>().notNull(),
    countryCodes: json("country_codes").$type<string[]>().notNull(),
    notes: varchar("notes", { length: 1000 }),
  },
  (t) => [index("trips_family_seq").on(t.familyId, t.serverSeq)],
);

export const itineraryItems = mysqlTable(
  "itinerary_items",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    tripId: uuid("trip_id").notNull(),
    date: date("date", { mode: "string" }).notNull(),
    time: char("time", { length: 5 }),
    title: varchar("title", { length: 120 }).notNull(),
    kind: mysqlEnum("kind", ["activity", "transfer", "meal", "free"]).notNull(),
    locationName: varchar("location_name", { length: 120 }),
    notes: varchar("notes", { length: 500 }),
    position: int("position").notNull(),
  },
  (t) => [index("itinerary_family_seq").on(t.familyId, t.serverSeq)],
);

export const bookings = mysqlTable(
  "bookings",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    tripId: uuid("trip_id").notNull(),
    type: mysqlEnum("type", ["flight", "hotel", "car", "train", "ferry", "activity", "insurance", "transfer"]).notNull(),
    provider: varchar("provider", { length: 120 }).notNull(),
    locatorEnc: cifrado("locator_enc"),
    startsAt: char("starts_at", { length: 16 }),
    endsAt: char("ends_at", { length: 16 }),
    fromPlace: varchar("from_place", { length: 80 }),
    toPlace: varchar("to_place", { length: 80 }),
    costCents: centimos("cost_cents"),
    paid: boolean("paid").notNull(),
    confirmed: boolean("confirmed").notNull(),
    notes: varchar("notes", { length: 500 }),
  },
  (t) => [index("bookings_family_seq").on(t.familyId, t.serverSeq)],
);

export const packingItems = mysqlTable(
  "packing_items",
  { ...sincronizable(), scope: ambitoFamiliar(), tripId: uuid("trip_id").notNull(), name: varchar("name", { length: 120 }).notNull(), assigneeId: uuid("assignee_id"), packed: boolean("packed").notNull() },
  (t) => [index("packing_family_seq").on(t.familyId, t.serverSeq)],
);

export const tripExperiences = mysqlTable(
  "trip_experiences",
  { ...sincronizable(), scope: ambitoFamiliar(), tripId: uuid("trip_id").notNull(), title: varchar("title", { length: 120 }).notNull(), achievementKey: varchar("achievement_key", { length: 60 }), done: boolean("done").notNull() },
  (t) => [index("experiences_family_seq").on(t.familyId, t.serverSeq)],
);

/** Enlaces entre módulos (docs/DATA_MODEL.md §1). Hoy solo gastos comunes de un viaje. */
export const entityLinks = mysqlTable(
  "entity_links",
  {
    ...sincronizable(),
    scope: ambitoFamiliar(),
    fromEntity: varchar("from_entity", { length: 40 }).notNull(),
    fromId: uuid("from_id").notNull(),
    toEntity: varchar("to_entity", { length: 40 }).notNull(),
    toId: uuid("to_id").notNull(),
    relation: mysqlEnum("relation", ["expense_of", "document_of", "task_of", "product_of", "related"]).notNull(),
  },
  (t) => [index("links_family_seq").on(t.familyId, t.serverSeq)],
);
