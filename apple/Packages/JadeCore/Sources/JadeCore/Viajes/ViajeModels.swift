import Foundation
import SwiftData

// Viajes (docs/DATA_MODEL.md §8). Todo es familiar. Las listas se guardan como texto separado por comas y las
// horas de reservas son la hora local del lugar (`AAAA-MM-DDTHH:mm`).

private func txt(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func jid(_ u: UUID) -> JSONValue { .string(u.uuidString.lowercased()) }
private func uid(_ v: JSONValue?) -> UUID? { v?.stringValue.flatMap(UUID.init(uuidString:)) }
private func lista(_ s: String) -> JSONValue { .array(s.split(separator: ",").map { .string(String($0)) }) }
private func texto(_ v: JSONValue?) -> String? { if case .array(let a)? = v { a.compactMap(\.stringValue).joined(separator: ",") } else { nil } }

@Model
public final class Trip {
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
    public var statusRaw: String
    public var startDate: String?
    public var endDate: String?
    public var budgetCents: Int64?
    public var participantsRaw: String
    public var countriesRaw: String
    public var notes: String?

    public init(id: UUID = .v7(), ownerId: UUID, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.title = ""
        self.statusRaw = ""
        self.startDate = nil
        self.endDate = nil
        self.budgetCents = nil
        self.participantsRaw = ""
        self.countriesRaw = ""
        self.notes = nil
    }
}

extension Trip: SyncableRecord {
    public static var entityName: String { "trips" }
    public static func predicate(id: UUID) -> Predicate<Trip> { #Predicate<Trip> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Trip { Trip(id: id, ownerId: ownerId, now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "title": .string(title),
            "status": .string(statusRaw),
            "startDate": txt(startDate),
            "endDate": txt(endDate),
            "budgetCents": budgetCents.map { .number(Double($0)) } ?? .null,
            "participantIds": lista(participantsRaw),
            "countryCodes": lista(countriesRaw),
            "notes": txt(notes),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        title = d["title"]?.stringValue ?? title
        statusRaw = d["status"]?.stringValue ?? statusRaw
        startDate = d["startDate"]?.stringValue
        endDate = d["endDate"]?.stringValue
        budgetCents = d["budgetCents"]?.doubleValue.map { Int64($0) }
        participantsRaw = texto(d["participantIds"]) ?? participantsRaw
        countriesRaw = texto(d["countryCodes"]) ?? countriesRaw
        notes = d["notes"]?.stringValue
    }
}

@Model
public final class ItineraryItem {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var tripId: UUID
    public var date: String
    public var time: String?
    public var title: String
    public var kindRaw: String
    public var locationName: String?
    public var notes: String?
    public var position: Int

    public init(id: UUID = .v7(), ownerId: UUID, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.tripId = UUID()
        self.date = ""
        self.time = nil
        self.title = ""
        self.kindRaw = ""
        self.locationName = nil
        self.notes = nil
        self.position = 0
    }
}

extension ItineraryItem: SyncableRecord {
    public static var entityName: String { "itinerary_items" }
    public static func predicate(id: UUID) -> Predicate<ItineraryItem> { #Predicate<ItineraryItem> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> ItineraryItem { ItineraryItem(id: id, ownerId: ownerId, now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "tripId": jid(tripId),
            "date": .string(date),
            "time": txt(time),
            "title": .string(title),
            "kind": .string(kindRaw),
            "locationName": txt(locationName),
            "notes": txt(notes),
            "position": .number(Double(position)),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        tripId = uid(d["tripId"]) ?? tripId
        date = d["date"]?.stringValue ?? date
        time = d["time"]?.stringValue
        title = d["title"]?.stringValue ?? title
        kindRaw = d["kind"]?.stringValue ?? kindRaw
        locationName = d["locationName"]?.stringValue
        notes = d["notes"]?.stringValue
        position = d["position"]?.doubleValue.map { Int($0) } ?? position
    }
}

@Model
public final class Booking {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var tripId: UUID
    public var typeRaw: String
    public var provider: String
    public var locator: String?
    public var startsAt: String?
    public var endsAt: String?
    public var fromPlace: String?
    public var toPlace: String?
    public var costCents: Int64?
    public var paid: Bool
    public var confirmed: Bool
    public var notes: String?

    public init(id: UUID = .v7(), ownerId: UUID, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.tripId = UUID()
        self.typeRaw = ""
        self.provider = ""
        self.locator = nil
        self.startsAt = nil
        self.endsAt = nil
        self.fromPlace = nil
        self.toPlace = nil
        self.costCents = nil
        self.paid = false
        self.confirmed = false
        self.notes = nil
    }
}

extension Booking: SyncableRecord {
    public static var entityName: String { "bookings" }
    public static func predicate(id: UUID) -> Predicate<Booking> { #Predicate<Booking> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Booking { Booking(id: id, ownerId: ownerId, now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "tripId": jid(tripId),
            "type": .string(typeRaw),
            "provider": .string(provider),
            "locator": txt(locator),
            "startsAt": txt(startsAt),
            "endsAt": txt(endsAt),
            "fromPlace": txt(fromPlace),
            "toPlace": txt(toPlace),
            "costCents": costCents.map { .number(Double($0)) } ?? .null,
            "paid": .bool(paid),
            "confirmed": .bool(confirmed),
            "notes": txt(notes),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        tripId = uid(d["tripId"]) ?? tripId
        typeRaw = d["type"]?.stringValue ?? typeRaw
        provider = d["provider"]?.stringValue ?? provider
        locator = d["locator"]?.stringValue
        startsAt = d["startsAt"]?.stringValue
        endsAt = d["endsAt"]?.stringValue
        fromPlace = d["fromPlace"]?.stringValue
        toPlace = d["toPlace"]?.stringValue
        costCents = d["costCents"]?.doubleValue.map { Int64($0) }
        if case .bool(let b)? = d["paid"] { paid = b }
        if case .bool(let b)? = d["confirmed"] { confirmed = b }
        notes = d["notes"]?.stringValue
    }
}

@Model
public final class PackingItem {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var tripId: UUID
    public var name: String
    public var assigneeId: UUID?
    public var packed: Bool

    public init(id: UUID = .v7(), ownerId: UUID, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.tripId = UUID()
        self.name = ""
        self.assigneeId = nil
        self.packed = false
    }
}

extension PackingItem: SyncableRecord {
    public static var entityName: String { "packing_items" }
    public static func predicate(id: UUID) -> Predicate<PackingItem> { #Predicate<PackingItem> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> PackingItem { PackingItem(id: id, ownerId: ownerId, now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "tripId": jid(tripId),
            "name": .string(name),
            "assigneeId": assigneeId.map(jid) ?? .null,
            "packed": .bool(packed),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        tripId = uid(d["tripId"]) ?? tripId
        name = d["name"]?.stringValue ?? name
        assigneeId = uid(d["assigneeId"])
        if case .bool(let b)? = d["packed"] { packed = b }
    }
}

@Model
public final class TripExperience {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var tripId: UUID
    public var title: String
    public var achievementKey: String?
    public var done: Bool

    public init(id: UUID = .v7(), ownerId: UUID, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.tripId = UUID()
        self.title = ""
        self.achievementKey = nil
        self.done = false
    }
}

extension TripExperience: SyncableRecord {
    public static var entityName: String { "trip_experiences" }
    public static func predicate(id: UUID) -> Predicate<TripExperience> { #Predicate<TripExperience> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> TripExperience { TripExperience(id: id, ownerId: ownerId, now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "tripId": jid(tripId),
            "title": .string(title),
            "achievementKey": txt(achievementKey),
            "done": .bool(done),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        tripId = uid(d["tripId"]) ?? tripId
        title = d["title"]?.stringValue ?? title
        achievementKey = d["achievementKey"]?.stringValue
        if case .bool(let b)? = d["done"] { done = b }
    }
}

@Model
public final class EntityLink {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var fromEntity: String
    public var fromId: UUID
    public var toEntity: String
    public var toId: UUID
    public var relation: String

    public init(id: UUID = .v7(), ownerId: UUID, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.fromEntity = ""
        self.fromId = UUID()
        self.toEntity = ""
        self.toId = UUID()
        self.relation = ""
    }
}

extension EntityLink: SyncableRecord {
    public static var entityName: String { "entity_links" }
    public static func predicate(id: UUID) -> Predicate<EntityLink> { #Predicate<EntityLink> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> EntityLink { EntityLink(id: id, ownerId: ownerId, now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "fromEntity": .string(fromEntity),
            "fromId": jid(fromId),
            "toEntity": .string(toEntity),
            "toId": jid(toId),
            "relation": .string(relation),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        fromEntity = d["fromEntity"]?.stringValue ?? fromEntity
        fromId = uid(d["fromId"]) ?? fromId
        toEntity = d["toEntity"]?.stringValue ?? toEntity
        toId = uid(d["toId"]) ?? toId
        relation = d["relation"]?.stringValue ?? relation
    }
}
