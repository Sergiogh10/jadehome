import Foundation
import SwiftData

// Modelos de la despensa (docs/DATA_MODEL.md §6). Siempre familiares. Las fechas «de calendario» (caducidad,
// compra) se guardan como texto `YYYY-MM-DD`, igual que en el contrato: no tienen hora ni zona.

private func uuid(_ v: JSONValue?) -> UUID? { v?.stringValue.flatMap(UUID.init(uuidString:)) }
private func opcional(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func opcional(_ n: Double?) -> JSONValue { n.map { .number($0) } ?? .null }

public enum Level: String, Codable, Sendable, CaseIterable { case available, low, out }
public enum MovementReason: String, Codable, Sendable { case purchase, consumed, cooked, expired, correction }

public enum DiaCalendario {
    nonisolated(unsafe) private static let formato: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    public static func texto(_ d: Date) -> String { formato.string(from: d) }
    public static func fecha(_ s: String?) -> Date? { s.flatMap { formato.date(from: $0) } }
}

@Model
public final class PantryLocation {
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
    public var icon: String
    public var position: Int

    public init(id: UUID = .v7(), ownerId: UUID, name: String, icon: String, position: Int = 0, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.name = name; self.icon = icon; self.position = position
    }
}

extension PantryLocation: SyncableRecord {
    public static var entityName: String { "pantry_locations" }
    public static func predicate(id: UUID) -> Predicate<PantryLocation> { #Predicate<PantryLocation> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> PantryLocation { PantryLocation(id: id, ownerId: ownerId, name: "", icon: "", now: createdAt) }
    public func syncPayload() -> JSONObject { ["name": .string(name), "icon": .string(icon), "position": .number(Double(position))] }
    public func applyPayload(_ d: JSONObject) {
        name = d["name"]?.stringValue ?? name
        icon = d["icon"]?.stringValue ?? icon
        position = d["position"]?.intValue ?? position
    }
}

@Model
public final class PantryItem {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var productId: UUID
    public var locationId: UUID
    /// Seguimiento exacto: cantidad. En el simple es nulo y manda `levelRaw`.
    public var quantity: Double?
    public var levelRaw: String?
    public var unit: String?
    public var purchasedOn: String?
    public var expiresOn: String?

    public init(id: UUID = .v7(), ownerId: UUID, productId: UUID, locationId: UUID, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.productId = productId; self.locationId = locationId; self.quantity = nil; self.levelRaw = Level.available.rawValue
        self.unit = nil; self.purchasedOn = nil; self.expiresOn = nil
    }

    public var level: Level? {
        get { levelRaw.flatMap(Level.init(rawValue:)) }
        set { levelRaw = newValue?.rawValue }
    }
    public var expiryDate: Date? { DiaCalendario.fecha(expiresOn) }
    /// Agotado: nivel «out» o cantidad exacta a cero.
    public var isOut: Bool { level == .out || (quantity != nil && (quantity ?? 0) <= 0) }
}

extension PantryItem: SyncableRecord {
    public static var entityName: String { "pantry_items" }
    public static func predicate(id: UUID) -> Predicate<PantryItem> { #Predicate<PantryItem> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> PantryItem { PantryItem(id: id, ownerId: ownerId, productId: UUID(), locationId: UUID(), now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "productId": .string(productId.uuidString.lowercased()), "locationId": .string(locationId.uuidString.lowercased()),
            "quantity": opcional(quantity), "level": opcional(levelRaw), "unit": opcional(unit),
            "purchasedOn": opcional(purchasedOn), "expiresOn": opcional(expiresOn),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        productId = uuid(d["productId"]) ?? productId
        locationId = uuid(d["locationId"]) ?? locationId
        quantity = d["quantity"]?.doubleValue
        levelRaw = d["level"]?.stringValue
        unit = d["unit"]?.stringValue
        purchasedOn = d["purchasedOn"]?.stringValue
        expiresOn = d["expiresOn"]?.stringValue
    }
}

/// Historial de cambios de cantidad: solo se añade.
@Model
public final class PantryMovement {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var pantryItemId: UUID
    public var delta: Double
    public var reasonRaw: String
    public var refEntity: String?
    public var refId: UUID?

    public init(id: UUID = .v7(), ownerId: UUID, pantryItemId: UUID, delta: Double, reason: MovementReason, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.pantryItemId = pantryItemId; self.delta = delta; self.reasonRaw = reason.rawValue; self.refEntity = nil; self.refId = nil
    }
    public var reason: MovementReason { MovementReason(rawValue: reasonRaw) ?? .correction }
}

extension PantryMovement: SyncableRecord {
    public static var entityName: String { "pantry_movements" }
    public static func predicate(id: UUID) -> Predicate<PantryMovement> { #Predicate<PantryMovement> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> PantryMovement { PantryMovement(id: id, ownerId: ownerId, pantryItemId: UUID(), delta: 0, reason: .correction, now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "pantryItemId": .string(pantryItemId.uuidString.lowercased()), "delta": .number(delta), "reason": .string(reasonRaw),
            "refEntity": opcional(refEntity), "refId": opcional(refId?.uuidString.lowercased()),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        pantryItemId = uuid(d["pantryItemId"]) ?? pantryItemId
        delta = d["delta"]?.doubleValue ?? delta
        reasonRaw = d["reason"]?.stringValue ?? reasonRaw
        refEntity = d["refEntity"]?.stringValue
        refId = uuid(d["refId"])
    }
}

/// Compra terminada. Solo lectura: la crea `confirm_purchase` en el servidor.
@Model
public final class Purchase {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var listId: UUID?
    public var storeId: UUID?
    public var date: String
    public var totalCents: Int64
    public var itemCount: Int
    public var scopeRaw: String

    public init(id: UUID = .v7(), ownerId: UUID, date: String, totalCents: Int64, itemCount: Int, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = false; self.conflictData = nil
        self.listId = nil; self.storeId = nil; self.date = date; self.totalCents = totalCents; self.itemCount = itemCount; self.scopeRaw = "family"
    }
}

extension Purchase: SyncableRecord {
    public static var entityName: String { "purchases" }
    public static func predicate(id: UUID) -> Predicate<Purchase> { #Predicate<Purchase> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Purchase { Purchase(id: id, ownerId: ownerId, date: "", totalCents: 0, itemCount: 0, now: createdAt) }
    public func syncPayload() -> JSONObject { [:] } // nunca se envía
    public func applyPayload(_ d: JSONObject) {
        listId = uuid(d["listId"])
        storeId = uuid(d["storeId"])
        date = d["date"]?.stringValue ?? date
        totalCents = d["totalCents"]?.int64Value ?? totalCents
        itemCount = d["itemCount"]?.intValue ?? itemCount
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
    }
}
