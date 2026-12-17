import Foundation
import SwiftData

// Deseos, regalos y planes (docs/DATA_MODEL.md §5). Deseos y planes son familiares; la reserva de un regalo es
// SIEMPRE privada de quien regala (docs/PRIVACY.md §4). El ámbito lo fija el servidor y no viaja.

private func txt(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func uid(_ v: JSONValue?) -> UUID? { v?.stringValue.flatMap(UUID.init(uuidString:)) }
private func ent(_ v: JSONValue?) -> Int64? { v?.doubleValue.map { Int64($0) } }
private func jid(_ u: UUID) -> JSONValue { .string(u.uuidString.lowercased()) }
private func num(_ n: Int64?) -> JSONValue { n.map { .number(Double($0)) } ?? .null }

public enum WishType: String, Codable, Sendable, CaseIterable { case product, experience }
public enum WishPriority: String, Codable, Sendable, CaseIterable { case low, medium, high }
public enum GiftStatus: String, Codable, Sendable, CaseIterable { case reserved, bought, wrapped, delivered }
public enum GiftOccasion: String, Codable, Sendable, CaseIterable { case birthday, anniversary, christmas, just_because, other }
public enum PlanCategory: String, Codable, Sendable, CaseIterable { case restaurants, food, cinema, series, culture, nature, adventure, sport, diving, getaway, wellness, experience, at_home }
public enum Season: String, Codable, Sendable, CaseIterable { case spring, summer, autumn, winter }
public enum PlanStatus: String, Codable, Sendable { case pending, done }

@Model
public final class Wish {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var typeRaw: String
    public var name: String
    public var url: String?
    public var approxPriceCents: Int64?
    public var size: String?
    public var color: String?
    public var variant: String?
    public var category: String?
    public var priorityRaw: String
    public var details: String?
    public var addedOn: String
    public var obtained: Bool

    public init(id: UUID = .v7(), ownerId: UUID, name: String, type: WishType, priority: WishPriority, addedOn: Date, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.name = name; self.typeRaw = type.rawValue; self.priorityRaw = priority.rawValue; self.addedOn = DiaCalendario.texto(addedOn); self.obtained = false
        self.url = nil; self.approxPriceCents = nil; self.size = nil; self.color = nil; self.variant = nil; self.category = nil; self.details = nil
    }
    public var type: WishType { get { WishType(rawValue: typeRaw) ?? .product } set { typeRaw = newValue.rawValue } }
    public var priority: WishPriority { get { WishPriority(rawValue: priorityRaw) ?? .medium } set { priorityRaw = newValue.rawValue } }
    public var price: Money? { approxPriceCents.map { Money(cents: $0) } }
}

extension Wish: SyncableRecord {
    public static var entityName: String { "wishes" }
    public static func predicate(id: UUID) -> Predicate<Wish> { #Predicate<Wish> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Wish { Wish(id: id, ownerId: ownerId, name: "", type: .product, priority: .medium, addedOn: createdAt, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["type": .string(typeRaw), "name": .string(name), "url": txt(url), "approxPriceCents": num(approxPriceCents), "size": txt(size), "color": txt(color),
         "variant": txt(variant), "category": txt(category), "priority": .string(priorityRaw), "description": txt(details), "addedOn": .string(addedOn), "obtained": .bool(obtained)]
    }
    public func applyPayload(_ d: JSONObject) {
        typeRaw = d["type"]?.stringValue ?? typeRaw
        name = d["name"]?.stringValue ?? name
        url = d["url"]?.stringValue
        approxPriceCents = ent(d["approxPriceCents"])
        size = d["size"]?.stringValue; color = d["color"]?.stringValue; variant = d["variant"]?.stringValue; category = d["category"]?.stringValue
        priorityRaw = d["priority"]?.stringValue ?? priorityRaw
        details = d["description"]?.stringValue
        addedOn = d["addedOn"]?.stringValue ?? addedOn
        if case .bool(let b)? = d["obtained"] { obtained = b }
    }
}

@Model
public final class GiftReservation {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var wishId: UUID
    public var statusRaw: String
    public var realPriceCents: Int64?
    public var boughtOn: String?
    public var deliverOn: String?
    public var privateNotes: String?
    public var occasionRaw: String

    public init(id: UUID = .v7(), ownerId: UUID, wishId: UUID, occasion: GiftOccasion, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.wishId = wishId; self.statusRaw = GiftStatus.reserved.rawValue; self.occasionRaw = occasion.rawValue
        self.realPriceCents = nil; self.boughtOn = nil; self.deliverOn = nil; self.privateNotes = nil
    }
    public var status: GiftStatus { get { GiftStatus(rawValue: statusRaw) ?? .reserved } set { statusRaw = newValue.rawValue } }
    public var occasion: GiftOccasion { get { GiftOccasion(rawValue: occasionRaw) ?? .other } set { occasionRaw = newValue.rawValue } }
}

extension GiftReservation: SyncableRecord {
    public static var entityName: String { "gift_reservations" }
    public static func predicate(id: UUID) -> Predicate<GiftReservation> { #Predicate<GiftReservation> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> GiftReservation { GiftReservation(id: id, ownerId: ownerId, wishId: id, occasion: .other, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["wishId": jid(wishId), "status": .string(statusRaw), "realPriceCents": num(realPriceCents), "boughtOn": txt(boughtOn), "deliverOn": txt(deliverOn),
         "privateNotes": txt(privateNotes), "occasion": .string(occasionRaw)]
    }
    public func applyPayload(_ d: JSONObject) {
        wishId = uid(d["wishId"]) ?? wishId
        statusRaw = d["status"]?.stringValue ?? statusRaw
        realPriceCents = ent(d["realPriceCents"])
        boughtOn = d["boughtOn"]?.stringValue; deliverOn = d["deliverOn"]?.stringValue; privateNotes = d["privateNotes"]?.stringValue
        occasionRaw = d["occasion"]?.stringValue ?? occasionRaw
    }
}

@Model
public final class Plan {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var title: String
    public var categoryRaw: String
    public var details: String?
    public var locationName: String?
    public var url: String?
    public var budgetCents: Int64?
    public var durationMinutes: Int?
    public var seasonsRaw: String
    public var statusRaw: String
    public var doneOn: String?
    public var rating: Int?

    public init(id: UUID = .v7(), ownerId: UUID, title: String, category: PlanCategory, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.title = title; self.categoryRaw = category.rawValue; self.statusRaw = PlanStatus.pending.rawValue; self.seasonsRaw = ""
        self.details = nil; self.locationName = nil; self.url = nil; self.budgetCents = nil; self.durationMinutes = nil; self.doneOn = nil; self.rating = nil
    }
    public var category: PlanCategory { get { PlanCategory(rawValue: categoryRaw) ?? .experience } set { categoryRaw = newValue.rawValue } }
    public var status: PlanStatus { get { PlanStatus(rawValue: statusRaw) ?? .pending } set { statusRaw = newValue.rawValue } }
    public var seasons: [Season] { get { seasonsRaw.split(separator: ",").compactMap { Season(rawValue: String($0)) } } set { seasonsRaw = newValue.map(\.rawValue).joined(separator: ",") } }
    public var budget: Money? { budgetCents.map { Money(cents: $0) } }
}

extension Plan: SyncableRecord {
    public static var entityName: String { "plans" }
    public static func predicate(id: UUID) -> Predicate<Plan> { #Predicate<Plan> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Plan { Plan(id: id, ownerId: ownerId, title: "", category: .experience, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["title": .string(title), "category": .string(categoryRaw), "description": txt(details), "locationName": txt(locationName), "url": txt(url), "budgetCents": num(budgetCents),
         "durationMinutes": num(durationMinutes.map(Int64.init)), "seasons": .array(seasons.map { .string($0.rawValue) }), "status": .string(statusRaw), "doneOn": txt(doneOn), "rating": num(rating.map(Int64.init))]
    }
    public func applyPayload(_ d: JSONObject) {
        title = d["title"]?.stringValue ?? title
        categoryRaw = d["category"]?.stringValue ?? categoryRaw
        details = d["description"]?.stringValue; locationName = d["locationName"]?.stringValue; url = d["url"]?.stringValue
        budgetCents = ent(d["budgetCents"])
        durationMinutes = ent(d["durationMinutes"]).map(Int.init)
        if case .array(let a)? = d["seasons"] { seasonsRaw = a.compactMap(\.stringValue).joined(separator: ",") }
        statusRaw = d["status"]?.stringValue ?? statusRaw
        doneOn = d["doneOn"]?.stringValue
        rating = ent(d["rating"]).map(Int.init)
    }
}

@Model
public final class PlanFavorite {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var planId: UUID

    public init(id: UUID = .v7(), ownerId: UUID, planId: UUID, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.planId = planId
    }
}

extension PlanFavorite: SyncableRecord {
    public static var entityName: String { "plan_favorites" }
    public static func predicate(id: UUID) -> Predicate<PlanFavorite> { #Predicate<PlanFavorite> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> PlanFavorite { PlanFavorite(id: id, ownerId: ownerId, planId: id, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["planId": jid(planId)]
    }
    public func applyPayload(_ d: JSONObject) {
        planId = uid(d["planId"]) ?? planId
    }
}

@Model
public final class PlanCollection {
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

    public init(id: UUID = .v7(), ownerId: UUID, name: String, icon: String, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.name = name; self.icon = icon
    }
}

extension PlanCollection: SyncableRecord {
    public static var entityName: String { "plan_collections" }
    public static func predicate(id: UUID) -> Predicate<PlanCollection> { #Predicate<PlanCollection> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> PlanCollection { PlanCollection(id: id, ownerId: ownerId, name: "", icon: "square.stack", now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["name": .string(name), "icon": .string(icon)]
    }
    public func applyPayload(_ d: JSONObject) {
        name = d["name"]?.stringValue ?? name
        icon = d["icon"]?.stringValue ?? icon
    }
}

@Model
public final class PlanCollectionItem {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var collectionId: UUID
    public var planId: UUID

    public init(id: UUID = .v7(), ownerId: UUID, collectionId: UUID, planId: UUID, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.collectionId = collectionId; self.planId = planId
    }
}

extension PlanCollectionItem: SyncableRecord {
    public static var entityName: String { "plan_collection_items" }
    public static func predicate(id: UUID) -> Predicate<PlanCollectionItem> { #Predicate<PlanCollectionItem> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> PlanCollectionItem { PlanCollectionItem(id: id, ownerId: ownerId, collectionId: id, planId: id, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["collectionId": jid(collectionId), "planId": jid(planId)]
    }
    public func applyPayload(_ d: JSONObject) {
        collectionId = uid(d["collectionId"]) ?? collectionId
        planId = uid(d["planId"]) ?? planId
    }
}

@Model
public final class WishImage {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var wishId: UUID
    public var attachmentId: UUID
    public var position: Int

    public init(id: UUID = .v7(), ownerId: UUID, wishId: UUID, attachmentId: UUID, position: Int = 0, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.wishId = wishId; self.attachmentId = attachmentId; self.position = position
    }
}

extension WishImage: SyncableRecord {
    public static var entityName: String { "wish_images" }
    public static func predicate(id: UUID) -> Predicate<WishImage> { #Predicate<WishImage> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> WishImage { WishImage(id: id, ownerId: ownerId, wishId: id, attachmentId: id, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["wishId": jid(wishId), "attachmentId": jid(attachmentId), "position": .number(Double(position))]
    }
    public func applyPayload(_ d: JSONObject) {
        wishId = uid(d["wishId"]) ?? wishId
        attachmentId = uid(d["attachmentId"]) ?? attachmentId
        position = ent(d["position"]).map(Int.init) ?? position
    }
}
