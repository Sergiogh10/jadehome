import Foundation
import SwiftData

// Cocina (docs/DATA_MODEL.md §6, docs/PHASE3_PLAN.md). Siempre familiar. Sin fotos hasta que exista /files.

private func opcional(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func opcional(_ u: UUID?) -> JSONValue { u.map { .string($0.uuidString.lowercased()) } ?? .null }
private func opcional(_ n: Int?) -> JSONValue { n.map { .number(Double($0)) } ?? .null }
private func uuid(_ v: JSONValue?) -> UUID? { v?.stringValue.flatMap(UUID.init(uuidString:)) }
private func entero(_ v: JSONValue?) -> Int? { v?.doubleValue.map { Int($0) } }

public enum Difficulty: String, Codable, Sendable, CaseIterable { case easy, medium, hard }

@Model
public final class Recipe {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var name: String
    public var servings: Int
    public var prepMinutes: Int?
    public var cookMinutes: Int?
    public var difficultyRaw: String
    public var categories: [String]
    public var source: String?
    public var rating: Int?
    public var isFavorite: Bool

    public init(id: UUID = .v7(), ownerId: UUID, name: String, servings: Int = 2, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.name = name; self.servings = servings; self.prepMinutes = nil; self.cookMinutes = nil
        self.difficultyRaw = Difficulty.easy.rawValue; self.categories = []; self.source = nil; self.rating = nil; self.isFavorite = false
    }
    public var difficulty: Difficulty { get { Difficulty(rawValue: difficultyRaw) ?? .easy } set { difficultyRaw = newValue.rawValue } }
    public var totalMinutes: Int? {
        guard prepMinutes != nil || cookMinutes != nil else { return nil }
        return (prepMinutes ?? 0) + (cookMinutes ?? 0)
    }
}

extension Recipe: SyncableRecord {
    public static var entityName: String { "recipes" }
    public static func predicate(id: UUID) -> Predicate<Recipe> { #Predicate<Recipe> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Recipe { Recipe(id: id, ownerId: ownerId, name: "", now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["name": .string(name), "servings": .number(Double(servings)), "prepMinutes": opcional(prepMinutes), "cookMinutes": opcional(cookMinutes),
         "difficulty": .string(difficultyRaw), "categories": .array(categories.map { .string($0) }), "source": opcional(source),
         "rating": opcional(rating), "isFavorite": .bool(isFavorite)]
    }
    public func applyPayload(_ d: JSONObject) {
        name = d["name"]?.stringValue ?? name
        servings = entero(d["servings"]) ?? servings
        prepMinutes = entero(d["prepMinutes"])
        cookMinutes = entero(d["cookMinutes"])
        difficultyRaw = d["difficulty"]?.stringValue ?? difficultyRaw
        if case .array(let a)? = d["categories"] { categories = a.compactMap(\.stringValue) } else { categories = [] }
        source = d["source"]?.stringValue
        rating = entero(d["rating"])
        if case .bool(let b)? = d["isFavorite"] { isFavorite = b }
    }
}

@Model
public final class RecipeIngredient {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var recipeId: UUID
    public var productId: UUID?
    public var name: String
    /// Cantidad para las `servings` de la receta.
    public var quantity: Double?
    public var unit: String?
    public var optional: Bool
    public var position: Int

    public init(id: UUID = .v7(), ownerId: UUID, recipeId: UUID, name: String, quantity: Double? = nil, unit: String? = nil, position: Int = 0, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.recipeId = recipeId; self.productId = nil; self.name = name; self.quantity = quantity; self.unit = unit; self.optional = false; self.position = position
    }
}

extension RecipeIngredient: SyncableRecord {
    public static var entityName: String { "recipe_ingredients" }
    public static func predicate(id: UUID) -> Predicate<RecipeIngredient> { #Predicate<RecipeIngredient> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> RecipeIngredient { RecipeIngredient(id: id, ownerId: ownerId, recipeId: UUID(), name: "", now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["recipeId": opcional(recipeId), "productId": opcional(productId), "name": .string(name), "quantity": quantity.map { .number($0) } ?? .null,
         "unit": opcional(unit), "optional": .bool(optional), "position": .number(Double(position))]
    }
    public func applyPayload(_ d: JSONObject) {
        recipeId = uuid(d["recipeId"]) ?? recipeId
        productId = uuid(d["productId"])
        name = d["name"]?.stringValue ?? name
        quantity = d["quantity"]?.doubleValue
        unit = d["unit"]?.stringValue
        if case .bool(let b)? = d["optional"] { optional = b }
        position = entero(d["position"]) ?? position
    }
}

@Model
public final class RecipeStep {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var recipeId: UUID
    public var position: Int
    public var text: String
    public var timerSeconds: Int?

    public init(id: UUID = .v7(), ownerId: UUID, recipeId: UUID, text: String, position: Int = 0, timerSeconds: Int? = nil, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.recipeId = recipeId; self.text = text; self.position = position; self.timerSeconds = timerSeconds
    }
}

extension RecipeStep: SyncableRecord {
    public static var entityName: String { "recipe_steps" }
    public static func predicate(id: UUID) -> Predicate<RecipeStep> { #Predicate<RecipeStep> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> RecipeStep { RecipeStep(id: id, ownerId: ownerId, recipeId: UUID(), text: "", now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["recipeId": opcional(recipeId), "position": .number(Double(position)), "text": .string(text), "timerSeconds": opcional(timerSeconds)]
    }
    public func applyPayload(_ d: JSONObject) {
        recipeId = uuid(d["recipeId"]) ?? recipeId
        position = entero(d["position"]) ?? position
        text = d["text"]?.stringValue ?? text
        timerSeconds = entero(d["timerSeconds"])
    }
}

@Model
public final class MealSlot {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var name: String
    public var position: Int
    public var enabled: Bool

    public init(id: UUID = .v7(), ownerId: UUID, name: String, position: Int = 0, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.name = name; self.position = position; self.enabled = true
    }
}

extension MealSlot: SyncableRecord {
    public static var entityName: String { "meal_slots" }
    public static func predicate(id: UUID) -> Predicate<MealSlot> { #Predicate<MealSlot> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> MealSlot { MealSlot(id: id, ownerId: ownerId, name: "", now: createdAt) }
    public func syncPayload() -> JSONObject { ["name": .string(name), "position": .number(Double(position)), "enabled": .bool(enabled)] }
    public func applyPayload(_ d: JSONObject) {
        name = d["name"]?.stringValue ?? name
        position = entero(d["position"]) ?? position
        if case .bool(let b)? = d["enabled"] { enabled = b }
    }
}

@Model
public final class MealPlanEntry {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    /// Día sin hora (`YYYY-MM-DD`).
    public var date: String
    public var slotId: UUID
    public var recipeId: UUID?
    public var freeText: String?
    public var servings: Int
    public var cookedAt: Date?

    public init(id: UUID = .v7(), ownerId: UUID, date: String, slotId: UUID, servings: Int = 2, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.date = date; self.slotId = slotId; self.recipeId = nil; self.freeText = nil; self.servings = servings; self.cookedAt = nil
    }
    public var day: Date? { DiaCalendario.fecha(date) }
}

extension MealPlanEntry: SyncableRecord {
    public static var entityName: String { "meal_plan_entries" }
    public static func predicate(id: UUID) -> Predicate<MealPlanEntry> { #Predicate<MealPlanEntry> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> MealPlanEntry { MealPlanEntry(id: id, ownerId: ownerId, date: DiaCalendario.texto(createdAt), slotId: UUID(), now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["date": .string(date), "slotId": opcional(slotId), "recipeId": opcional(recipeId), "freeText": opcional(freeText), "servings": .number(Double(servings)),
         "cookedAt": cookedAt.map { .string(ISO8601DateFormatter.conFracciones.string(from: $0)) } ?? .null]
    }
    public func applyPayload(_ d: JSONObject) {
        date = d["date"]?.stringValue ?? date
        slotId = uuid(d["slotId"]) ?? slotId
        recipeId = uuid(d["recipeId"])
        freeText = d["freeText"]?.stringValue
        servings = entero(d["servings"]) ?? servings
        if let s = d["cookedAt"]?.stringValue { cookedAt = ISO8601DateFormatter.conFracciones.date(from: s) ?? ISO8601DateFormatter().date(from: s) } else { cookedAt = nil }
    }
}
