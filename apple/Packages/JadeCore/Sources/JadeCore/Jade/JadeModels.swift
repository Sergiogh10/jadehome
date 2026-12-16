import Foundation
import SwiftData

// Jade (docs/DATA_MODEL.md §8). Siempre familiar. `Pet` y no `Animal`: es el nombre del contrato.

private func opcional(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func opcional(_ u: UUID?) -> JSONValue { u.map { .string($0.uuidString.lowercased()) } ?? .null }
private func fecha(_ v: JSONValue?) -> Date? {
    guard let s = v?.stringValue else { return nil }
    return ISO8601DateFormatter.conFracciones.date(from: s) ?? ISO8601DateFormatter().date(from: s)
}

public enum Species: String, Codable, Sendable, CaseIterable { case cat, dog, other }
public enum PetSex: String, Codable, Sendable, CaseIterable { case female, male, unknown }
public enum PetEventType: String, Codable, Sendable, CaseIterable { case fed, medication, care, vaccine, deworming, vet_visit, weight, note }

@Model
public final class Pet {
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
    public var speciesRaw: String
    public var breed: String?
    public var sexRaw: String
    public var birthDate: String?
    public var foodNotes: String?
    public var notes: String?

    public init(id: UUID = .v7(), ownerId: UUID, name: String, species: Species = .cat, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.name = name; self.speciesRaw = species.rawValue; self.breed = nil; self.sexRaw = PetSex.unknown.rawValue
        self.birthDate = nil; self.foodNotes = nil; self.notes = nil
    }
    public var species: Species { get { Species(rawValue: speciesRaw) ?? .other } set { speciesRaw = newValue.rawValue } }
    public var sex: PetSex { get { PetSex(rawValue: sexRaw) ?? .unknown } set { sexRaw = newValue.rawValue } }

    /// Edad en años completos, o `nil` si no hay fecha de nacimiento.
    public func edad(hoy: Date = .now, calendario: Calendar = .jade) -> Int? {
        guard let n = DiaCalendario.fecha(birthDate) else { return nil }
        return calendario.dateComponents([.year], from: n, to: hoy).year
    }
}

extension Pet: SyncableRecord {
    public static var entityName: String { "pets" }
    public static func predicate(id: UUID) -> Predicate<Pet> { #Predicate<Pet> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Pet { Pet(id: id, ownerId: ownerId, name: "", now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["name": .string(name), "species": .string(speciesRaw), "breed": opcional(breed), "sex": .string(sexRaw),
         "birthDate": opcional(birthDate), "foodNotes": opcional(foodNotes), "notes": opcional(notes)]
    }
    public func applyPayload(_ d: JSONObject) {
        name = d["name"]?.stringValue ?? name
        speciesRaw = d["species"]?.stringValue ?? speciesRaw
        breed = d["breed"]?.stringValue
        sexRaw = d["sex"]?.stringValue ?? sexRaw
        birthDate = d["birthDate"]?.stringValue
        foodNotes = d["foodNotes"]?.stringValue
        notes = d["notes"]?.stringValue
    }
}

/// Una acción registrada: comió, medicación, cuidado (arenero, cepillado…), vacuna, peso…
@Model
public final class PetEvent {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var petId: UUID
    public var typeRaw: String
    public var occurredAt: Date
    public var performedBy: UUID
    /// Peso en kg (solo `weight`).
    public var value: Double?
    public var details: String?
    public var nextDueOn: String?

    public init(id: UUID = .v7(), ownerId: UUID, petId: UUID, type: PetEventType, occurredAt: Date, performedBy: UUID, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.petId = petId; self.typeRaw = type.rawValue; self.occurredAt = occurredAt; self.performedBy = performedBy
        self.value = nil; self.details = nil; self.nextDueOn = nil
    }
    public var type: PetEventType { get { PetEventType(rawValue: typeRaw) ?? .note } set { typeRaw = newValue.rawValue } }
}

extension PetEvent: SyncableRecord {
    public static var entityName: String { "pet_events" }
    public static func predicate(id: UUID) -> Predicate<PetEvent> { #Predicate<PetEvent> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> PetEvent {
        PetEvent(id: id, ownerId: ownerId, petId: UUID(), type: .note, occurredAt: createdAt, performedBy: ownerId, now: createdAt)
    }
    public func syncPayload() -> JSONObject {
        ["petId": opcional(petId), "type": .string(typeRaw), "occurredAt": .string(ISO8601DateFormatter.conFracciones.string(from: occurredAt)),
         "performedBy": opcional(performedBy), "value": value.map { .number($0) } ?? .null, "details": opcional(details), "nextDueOn": opcional(nextDueOn)]
    }
    public func applyPayload(_ d: JSONObject) {
        petId = d["petId"]?.stringValue.flatMap(UUID.init(uuidString:)) ?? petId
        typeRaw = d["type"]?.stringValue ?? typeRaw
        occurredAt = fecha(d["occurredAt"]) ?? occurredAt
        performedBy = d["performedBy"]?.stringValue.flatMap(UUID.init(uuidString:)) ?? performedBy
        value = d["value"]?.doubleValue
        details = d["details"]?.stringValue
        nextDueOn = d["nextDueOn"]?.stringValue
    }
}

/// Rutina de cuidado (p. ej. «Pienso noche» cada día a las 21:00). Alimenta las comidas del día y los recordatorios.
@Model
public final class PetSchedule {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var petId: UUID
    public var typeRaw: String
    public var name: String
    public var rrule: String
    public var timeOfDay: String?
    public var dose: String?
    public var active: Bool

    public init(id: UUID = .v7(), ownerId: UUID, petId: UUID, type: PetEventType, name: String, rrule: String, timeOfDay: String?, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.petId = petId; self.typeRaw = type.rawValue; self.name = name; self.rrule = rrule; self.timeOfDay = timeOfDay; self.dose = nil; self.active = true
    }
    public var type: PetEventType { PetEventType(rawValue: typeRaw) ?? .note }
}

extension PetSchedule: SyncableRecord {
    public static var entityName: String { "pet_schedules" }
    public static func predicate(id: UUID) -> Predicate<PetSchedule> { #Predicate<PetSchedule> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> PetSchedule {
        PetSchedule(id: id, ownerId: ownerId, petId: UUID(), type: .fed, name: "", rrule: "FREQ=DAILY", timeOfDay: nil, now: createdAt)
    }
    public func syncPayload() -> JSONObject {
        ["petId": opcional(petId), "type": .string(typeRaw), "name": .string(name), "rrule": .string(rrule),
         "timeOfDay": opcional(timeOfDay), "dose": opcional(dose), "active": .bool(active)]
    }
    public func applyPayload(_ d: JSONObject) {
        petId = d["petId"]?.stringValue.flatMap(UUID.init(uuidString:)) ?? petId
        typeRaw = d["type"]?.stringValue ?? typeRaw
        name = d["name"]?.stringValue ?? name
        rrule = d["rrule"]?.stringValue ?? rrule
        timeOfDay = d["timeOfDay"]?.stringValue
        dose = d["dose"]?.stringValue
        if case .bool(let b)? = d["active"] { active = b }
    }
}
