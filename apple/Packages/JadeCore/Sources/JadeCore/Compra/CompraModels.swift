import Foundation
import SwiftData

// Modelos de la compra (docs/DATA_MODEL.md §6). Todos son SIEMPRE familiares: no tienen `scope` en el contrato.
// Quién añadió algo es `ownerId`. Las vistas nunca los escriben: pasan por `ShoppingRepository`.

private func fecha(_ v: JSONValue?) -> Date? {
    guard let s = v?.stringValue else { return nil }
    return ISO8601DateFormatter.conFracciones.date(from: s) ?? ISO8601DateFormatter().date(from: s)
}
private func texto(_ d: Date?) -> JSONValue { d.map { .string(ISO8601DateFormatter.conFracciones.string(from: $0)) } ?? .null }
private func opcional(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func opcional(_ n: Double?) -> JSONValue { n.map { .number($0) } ?? .null }
private func opcional(_ n: Int64?) -> JSONValue { n.map { .number(Double($0)) } ?? .null }
private func opcional(_ u: UUID?) -> JSONValue { u.map { .string($0.uuidString.lowercased()) } ?? .null }
private func uuid(_ v: JSONValue?) -> UUID? { v?.stringValue.flatMap(UUID.init(uuidString:)) }

extension ISO8601DateFormatter {
    nonisolated(unsafe) static let conFracciones: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

@Model
public final class Store {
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
    public var color: String
    public var categoryOrder: [String]

    public init(id: UUID = .v7(), ownerId: UUID, name: String, color: String, categoryOrder: [String] = [], now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.name = name; self.color = color; self.categoryOrder = categoryOrder
    }
}

extension Store: SyncableRecord {
    public static var entityName: String { "stores" }
    public static func predicate(id: UUID) -> Predicate<Store> { #Predicate<Store> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Store { Store(id: id, ownerId: ownerId, name: "", color: "", now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["name": .string(name), "color": .string(color), "categoryOrder": .array(categoryOrder.map { .string($0) })]
    }
    public func applyPayload(_ d: JSONObject) {
        name = d["name"]?.stringValue ?? name
        color = d["color"]?.stringValue ?? color
        if case .array(let a)? = d["categoryOrder"] { categoryOrder = a.compactMap(\.stringValue) }
    }
}

public enum Tracking: String, Codable, Sendable, CaseIterable { case exact, simple }

@Model
public final class Product {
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
    public var brand: String?
    public var barcode: String?
    public var category: String?
    public var defaultUnit: String?
    public var trackingRaw: String
    public var minQuantity: Double?
    /// Precio habitual en céntimos enteros.
    public var usualPriceCents: Int64?
    public var defaultLocationId: UUID?
    public var autoRestock: Bool

    public init(id: UUID = .v7(), ownerId: UUID, name: String, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.name = name; self.brand = nil; self.barcode = nil; self.category = nil; self.defaultUnit = nil
        self.trackingRaw = Tracking.simple.rawValue; self.minQuantity = nil; self.usualPriceCents = nil
        self.defaultLocationId = nil; self.autoRestock = false
    }

    public var tracking: Tracking {
        get { Tracking(rawValue: trackingRaw) ?? .simple }
        set { trackingRaw = newValue.rawValue }
    }
}

extension Product: SyncableRecord {
    public static var entityName: String { "products" }
    public static func predicate(id: UUID) -> Predicate<Product> { #Predicate<Product> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Product { Product(id: id, ownerId: ownerId, name: "", now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "name": .string(name), "brand": opcional(brand), "barcode": opcional(barcode), "category": opcional(category),
            "defaultUnit": opcional(defaultUnit), "tracking": .string(trackingRaw), "minQuantity": opcional(minQuantity),
            "usualPriceCents": opcional(usualPriceCents), "defaultLocationId": opcional(defaultLocationId), "autoRestock": .bool(autoRestock),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        name = d["name"]?.stringValue ?? name
        brand = d["brand"]?.stringValue
        barcode = d["barcode"]?.stringValue
        category = d["category"]?.stringValue
        defaultUnit = d["defaultUnit"]?.stringValue
        trackingRaw = d["tracking"]?.stringValue ?? trackingRaw
        minQuantity = d["minQuantity"]?.doubleValue
        usualPriceCents = d["usualPriceCents"]?.int64Value
        defaultLocationId = uuid(d["defaultLocationId"])
        autoRestock = d["autoRestock"]?.boolValue ?? false
    }
}

@Model
public final class ShoppingList {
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
    public var storeId: UUID?
    public var statusRaw: String
    public var archivedAt: Date?

    public init(id: UUID = .v7(), ownerId: UUID, name: String, storeId: UUID? = nil, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.name = name; self.storeId = storeId; self.statusRaw = "active"; self.archivedAt = nil
    }

    public var isArchived: Bool { statusRaw == "archived" }
}

extension ShoppingList: SyncableRecord {
    public static var entityName: String { "shopping_lists" }
    public static func predicate(id: UUID) -> Predicate<ShoppingList> { #Predicate<ShoppingList> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> ShoppingList { ShoppingList(id: id, ownerId: ownerId, name: "", now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["name": .string(name), "storeId": opcional(storeId), "status": .string(statusRaw), "archivedAt": texto(archivedAt)]
    }
    public func applyPayload(_ d: JSONObject) {
        name = d["name"]?.stringValue ?? name
        storeId = uuid(d["storeId"])
        statusRaw = d["status"]?.stringValue ?? statusRaw
        archivedAt = fecha(d["archivedAt"])
    }
}

@Model
public final class ShoppingItem {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var listId: UUID
    public var productId: UUID?
    public var name: String
    public var quantity: Double?
    public var unit: String?
    public var category: String?
    public var notes: String?
    public var priceCents: Int64?
    public var checkedBy: UUID?
    public var checkedAt: Date?
    public var position: Int

    public init(id: UUID = .v7(), ownerId: UUID, listId: UUID, name: String, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.listId = listId; self.productId = nil; self.name = name; self.quantity = 1; self.unit = nil; self.category = nil
        self.notes = nil; self.priceCents = nil; self.checkedBy = nil; self.checkedAt = nil; self.position = 0
    }

    public var isChecked: Bool { checkedAt != nil }
}

extension ShoppingItem: SyncableRecord {
    public static var entityName: String { "shopping_items" }
    public static func predicate(id: UUID) -> Predicate<ShoppingItem> { #Predicate<ShoppingItem> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> ShoppingItem { ShoppingItem(id: id, ownerId: ownerId, listId: UUID(), name: "", now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "listId": opcional(listId), "productId": opcional(productId), "name": .string(name), "quantity": opcional(quantity),
            "unit": opcional(unit), "category": opcional(category), "notes": opcional(notes), "priceCents": opcional(priceCents),
            "checkedBy": opcional(checkedBy), "checkedAt": texto(checkedAt), "position": .number(Double(position)),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        listId = uuid(d["listId"]) ?? listId
        productId = uuid(d["productId"])
        name = d["name"]?.stringValue ?? name
        quantity = d["quantity"]?.doubleValue
        unit = d["unit"]?.stringValue
        category = d["category"]?.stringValue
        notes = d["notes"]?.stringValue
        priceCents = d["priceCents"]?.int64Value
        checkedBy = uuid(d["checkedBy"])
        checkedAt = fecha(d["checkedAt"])
        position = d["position"]?.intValue ?? position
    }
}
