import Foundation
import SwiftData

@Model
public final class Tag {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var scopeRaw: String
    /// Última versión conocida del servidor (0 si nunca se envió).
    public var version: Int
    public var serverSeq: Int64
    public var name: String
    public var color: String
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    /// Hay cambios locales sin confirmar por el servidor.
    public var pendingSync: Bool
    /// Copia del servidor cuando ha cambiado a la vez que la mía (JSON de `SyncRecordDTO`).
    public var conflictData: Data?

    public init(id: UUID = UUID.v7(), ownerId: UUID, scope: ScopeKind, name: String, color: String, now: Date = .now) {
        self.id = id
        self.ownerId = ownerId
        self.scopeRaw = scope.rawValue
        self.version = 0
        self.serverSeq = 0
        self.name = name
        self.color = color
        self.createdAt = now
        self.updatedAt = now
        self.deletedAt = nil
        self.pendingSync = true
        self.conflictData = nil
    }

    public var scope: ScopeKind {
        get { ScopeKind(rawValue: scopeRaw) ?? .personal }
        set { scopeRaw = newValue.rawValue }
    }
}

extension Tag: SyncableRecord {
    public static var entityName: String { "tags" }
    public static func predicate(id: UUID) -> Predicate<Tag> { #Predicate<Tag> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Tag {
        Tag(id: id, ownerId: ownerId, scope: .personal, name: "", color: "", now: createdAt)
    }
    public func syncPayload() -> JSONObject {
        ["name": .string(name), "color": .string(color), "scope": .string(scopeRaw)]
    }
    public func applyPayload(_ data: JSONObject) {
        name = data["name"]?.stringValue ?? name
        color = data["color"]?.stringValue ?? color
        scopeRaw = data["scope"]?.stringValue ?? scopeRaw
    }
}

/// Bandeja de salida: un registro pendiente por cambio local. El contenido se lee del registro al enviar.
@Model
public final class OutboxEntry {
    /// Único por convención: `enqueue` comprueba antes de insertar (el atributo .unique de SwiftData falla aquí).
    public var recordId: UUID
    /// Ojo: no llamarlo `entity`, choca con `NSManagedObject.entity`.
    public var entityName: String
    public var createdAt: Date
    public var attempts: Int

    public init(recordId: UUID, entity: String = "tags", createdAt: Date = .now) {
        self.recordId = recordId
        self.entityName = entity
        self.createdAt = createdAt
        self.attempts = 0
    }
}

/// Cursor de sincronización (una sola fila).
@Model
public final class SyncState {
    public var cursor: Int64
    public var lastSyncAt: Date?
    /// Tipos de registro que entendía la versión de la app que avanzó el cursor.
    public var tiposConocidos: String?
    public init(cursor: Int64 = 0) { self.cursor = cursor }
}

public enum SyncCoding {
    public static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
    public static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
}

public enum JadeSchema {
    public static let types: [any PersistentModel.Type] = [Tag.self, Store.self, Product.self, ShoppingList.self, ShoppingItem.self, PantryLocation.self, PantryItem.self, PantryMovement.self, Purchase.self, Room.self, TaskList.self, HomeTask.self, TaskCompletion.self, Pet.self, PetEvent.self, PetSchedule.self, Recipe.self, RecipeIngredient.self, RecipeStep.self, MealSlot.self, MealPlanEntry.self, FinAccount.self, FinCategory.self, FinTransaction.self, FinRecurringRule.self, FinBudget.self, FinGoal.self, FinGoalContribution.self, FinValuation.self, Subscription.self, SubscriptionPrice.self, FamContribution.self, FamLiability.self, FamInsurance.self, FamUtility.self, Wish.self, WishImage.self, GiftReservation.self, Plan.self, PlanFavorite.self, PlanCollection.self, PlanCollectionItem.self, CountryVisit.self, CountryPatch.self, AchievementUnlock.self, DreamDestination.self, DreamPref.self, Trip.self, ItineraryItem.self, Booking.self, PackingItem.self, TripExperience.self, EntityLink.self, ActivityEntry.self, OutboxEntry.self, SyncState.self]

    public static func container(inMemory: Bool = false) throws -> ModelContainer {
        try ModelContainer(for: Schema(types), configurations: ModelConfiguration(isStoredInMemoryOnly: inMemory))
    }
}

extension UUID {
    /// UUID v7 (ordenable por tiempo), generado en el dispositivo.
    public static func v7(now: Date = .now) -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 6..<16 { bytes[i] = UInt8.random(in: 0...255) }
        let ms = UInt64(now.timeIntervalSince1970 * 1000)
        for i in 0..<6 { bytes[i] = UInt8((ms >> UInt64(8 * (5 - i))) & 0xFF) }
        bytes[6] = (bytes[6] & 0x0F) | 0x70
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
