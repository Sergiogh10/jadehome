import Foundation
import SwiftData

// Pasaporte (docs/DATA_MODEL.md §8). Todo es familiar; el ámbito lo fija el servidor y no viaja.
// Los conjuntos (personas, estaciones) se guardan como texto separado por comas.

private func txt(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func ids(_ s: String) -> [UUID] { s.split(separator: ",").compactMap { UUID(uuidString: String($0)) } }
private func unir(_ u: [UUID]) -> String { u.map { $0.uuidString.lowercased() }.joined(separator: ",") }
private func lista(_ s: String) -> JSONValue { .array(s.split(separator: ",").map { .string(String($0)) }) }
private func texto(_ v: JSONValue?) -> String? { if case .array(let a)? = v { a.compactMap(\.stringValue).joined(separator: ",") } else { nil } }

public enum VisitSource: String, Codable, Sendable { case trip, manual }
public enum PatchPhysical: String, Codable, Sendable { case have, pending }
public enum DreamPriority: String, Codable, Sendable, CaseIterable { case low, medium, high }
public enum Estacion: String, Sendable, CaseIterable { case spring, summer, autumn, winter }
public enum DreamInterest: String, Codable, Sendable, CaseIterable { case love, like, maybe }

@Model
public final class CountryVisit {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var countryCode: String
    public var userIdsRaw: String
    public var firstVisitOn: String?
    public var sourceRaw: String

    public init(id: UUID = .v7(), ownerId: UUID, countryCode: String, userIds: [UUID], now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.countryCode = countryCode; self.userIdsRaw = unir(userIds); self.firstVisitOn = nil; self.sourceRaw = VisitSource.manual.rawValue
    }
    public var userIds: [UUID] { get { ids(userIdsRaw) } set { userIdsRaw = unir(newValue) } }
}

extension CountryVisit: SyncableRecord {
    public static var entityName: String { "country_visits" }
    public static func predicate(id: UUID) -> Predicate<CountryVisit> { #Predicate<CountryVisit> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> CountryVisit { CountryVisit(id: id, ownerId: ownerId, countryCode: "", userIds: [], now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["countryCode": .string(countryCode), "userIds": lista(userIdsRaw), "firstVisitOn": txt(firstVisitOn), "source": .string(sourceRaw)]
    }
    public func applyPayload(_ d: JSONObject) {
        countryCode = d["countryCode"]?.stringValue ?? countryCode
        userIdsRaw = texto(d["userIds"]) ?? userIdsRaw
        firstVisitOn = d["firstVisitOn"]?.stringValue
        sourceRaw = d["source"]?.stringValue ?? sourceRaw
    }
}

@Model
public final class CountryPatch {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var countryCode: String
    public var physicalRaw: String
    public var obtainedOn: String?
    public var notes: String?

    public init(id: UUID = .v7(), ownerId: UUID, countryCode: String, physical: PatchPhysical, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.countryCode = countryCode; self.physicalRaw = physical.rawValue; self.obtainedOn = nil; self.notes = nil
    }
    public var physical: PatchPhysical { get { PatchPhysical(rawValue: physicalRaw) ?? .pending } set { physicalRaw = newValue.rawValue } }
}

extension CountryPatch: SyncableRecord {
    public static var entityName: String { "patches" }
    public static func predicate(id: UUID) -> Predicate<CountryPatch> { #Predicate<CountryPatch> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> CountryPatch { CountryPatch(id: id, ownerId: ownerId, countryCode: "", physical: .pending, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["countryCode": .string(countryCode), "physicalStatus": .string(physicalRaw), "obtainedOn": txt(obtainedOn), "notes": txt(notes)]
    }
    public func applyPayload(_ d: JSONObject) {
        countryCode = d["countryCode"]?.stringValue ?? countryCode
        physicalRaw = d["physicalStatus"]?.stringValue ?? physicalRaw
        obtainedOn = d["obtainedOn"]?.stringValue
        notes = d["notes"]?.stringValue
    }
}

@Model
public final class AchievementUnlock {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var achievementKey: String
    public var unlockedOn: String
    public var confirmedByRaw: String

    public init(id: UUID = .v7(), ownerId: UUID, achievementKey: String, unlockedOn: String, confirmedBy: [UUID], now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.achievementKey = achievementKey; self.unlockedOn = unlockedOn; self.confirmedByRaw = unir(confirmedBy)
    }
}

extension AchievementUnlock: SyncableRecord {
    public static var entityName: String { "achievement_unlocks" }
    public static func predicate(id: UUID) -> Predicate<AchievementUnlock> { #Predicate<AchievementUnlock> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> AchievementUnlock { AchievementUnlock(id: id, ownerId: ownerId, achievementKey: "", unlockedOn: "", confirmedBy: [], now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["achievementKey": .string(achievementKey), "unlockedOn": .string(unlockedOn), "confirmedBy": lista(confirmedByRaw)]
    }
    public func applyPayload(_ d: JSONObject) {
        achievementKey = d["achievementKey"]?.stringValue ?? achievementKey
        unlockedOn = d["unlockedOn"]?.stringValue ?? unlockedOn
        confirmedByRaw = texto(d["confirmedBy"]) ?? confirmedByRaw
    }
}

@Model
public final class DreamDestination {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var countryCode: String
    public var region: String?
    public var priorityRaw: String
    public var seasonsRaw: String
    public var budgetCents: Int64?
    public var notes: String?

    public init(id: UUID = .v7(), ownerId: UUID, countryCode: String, priority: DreamPriority, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.countryCode = countryCode; self.priorityRaw = priority.rawValue; self.seasonsRaw = ""
        self.region = nil; self.budgetCents = nil; self.notes = nil
    }
    public var priority: DreamPriority { get { DreamPriority(rawValue: priorityRaw) ?? .medium } set { priorityRaw = newValue.rawValue } }
    public var budget: Money? { budgetCents.map { Money(cents: $0) } }
    public var seasons: Set<Estacion> {
        get { Set(seasonsRaw.split(separator: ",").compactMap { Estacion(rawValue: String($0)) }) }
        set { seasonsRaw = Estacion.allCases.filter(newValue.contains).map(\.rawValue).joined(separator: ",") }
    }
}

extension DreamDestination: SyncableRecord {
    public static var entityName: String { "dream_destinations" }
    public static func predicate(id: UUID) -> Predicate<DreamDestination> { #Predicate<DreamDestination> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> DreamDestination { DreamDestination(id: id, ownerId: ownerId, countryCode: "", priority: .medium, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["countryCode": .string(countryCode), "region": txt(region), "priority": .string(priorityRaw), "seasons": lista(seasonsRaw),
         "budgetCents": budgetCents.map { .number(Double($0)) } ?? .null, "notes": txt(notes)]
    }
    public func applyPayload(_ d: JSONObject) {
        countryCode = d["countryCode"]?.stringValue ?? countryCode
        region = d["region"]?.stringValue
        priorityRaw = d["priority"]?.stringValue ?? priorityRaw
        seasonsRaw = texto(d["seasons"]) ?? seasonsRaw
        budgetCents = d["budgetCents"]?.doubleValue.map { Int64($0) }
        notes = d["notes"]?.stringValue
    }
}

@Model
public final class DreamPref {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var destinationId: UUID
    public var interestRaw: String

    public init(id: UUID = .v7(), ownerId: UUID, destinationId: UUID, interest: DreamInterest, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.destinationId = destinationId; self.interestRaw = interest.rawValue
    }
    public var interest: DreamInterest { get { DreamInterest(rawValue: interestRaw) ?? .like } set { interestRaw = newValue.rawValue } }
}

extension DreamPref: SyncableRecord {
    public static var entityName: String { "dream_destination_prefs" }
    public static func predicate(id: UUID) -> Predicate<DreamPref> { #Predicate<DreamPref> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> DreamPref { DreamPref(id: id, ownerId: ownerId, destinationId: id, interest: .like, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["destinationId": .string(destinationId.uuidString.lowercased()), "interest": .string(interestRaw)]
    }
    public func applyPayload(_ d: JSONObject) {
        destinationId = d["destinationId"]?.stringValue.flatMap(UUID.init(uuidString:)) ?? destinationId
        interestRaw = d["interest"]?.stringValue ?? interestRaw
    }
}
