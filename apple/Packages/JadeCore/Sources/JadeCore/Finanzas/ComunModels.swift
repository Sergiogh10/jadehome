import Foundation
import SwiftData

// Dinero común (docs/DATA_MODEL.md §4). Siempre familiar: el `scope` no viaja, lo fija el servidor.
// No hay repartos ni saldo entre los integrantes.

private func txt(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func uid(_ v: JSONValue?) -> UUID? { v?.stringValue.flatMap(UUID.init(uuidString:)) }
private func ent(_ v: JSONValue?) -> Int64? { v?.doubleValue.map { Int64($0) } }
private func jid(_ u: UUID) -> JSONValue { .string(u.uuidString.lowercased()) }
private func num(_ n: Int64) -> JSONValue { .number(Double(n)) }

/// Cada cuánto se paga un fijo de la casa.
public enum FixedCycle: String, Codable, Sendable, CaseIterable {
    case monthly, bimonthly, quarterly, yearly
    public var meses: Int64 { switch self { case .monthly: 1; case .bimonthly: 2; case .quarterly: 3; case .yearly: 12 } }
}
public enum InsuranceType: String, Codable, Sendable, CaseIterable { case home, life, car, health, pet, travel, other }
public enum UtilityType: String, Codable, Sendable, CaseIterable { case electricity, water, gas, internet, phone, community, other }

@Model
public final class FamContribution {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var amountCents: Int64
    public var date: String
    public var toAccountId: UUID
    public var notes: String?

    public init(id: UUID = .v7(), ownerId: UUID, toAccountId: UUID, amount: Money, date: Date, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.toAccountId = toAccountId; self.amountCents = amount.cents; self.date = DiaCalendario.texto(date); self.notes = nil
    }
    public var amount: Money { Money(cents: amountCents) }
}

extension FamContribution: SyncableRecord {
    public static var entityName: String { "fam_contributions" }
    public static func predicate(id: UUID) -> Predicate<FamContribution> { #Predicate<FamContribution> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FamContribution { FamContribution(id: id, ownerId: ownerId, toAccountId: id, amount: .zero, date: createdAt, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["amountCents": num(amountCents), "date": .string(date), "toAccountId": jid(toAccountId), "notes": txt(notes)]
    }
    public func applyPayload(_ d: JSONObject) {
        amountCents = ent(d["amountCents"]) ?? amountCents
        date = d["date"]?.stringValue ?? date
        toAccountId = uid(d["toAccountId"]) ?? toAccountId
        notes = d["notes"]?.stringValue
    }
}

@Model
public final class FamLiability {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var accountId: UUID
    public var principalCents: Int64
    public var interestRateBp: Int
    public var termMonths: Int
    public var startDate: String
    public var monthlyPaymentCents: Int64
    public var lender: String?

    public init(id: UUID = .v7(), ownerId: UUID, accountId: UUID, principal: Money, interestRateBp: Int, termMonths: Int, startDate: Date, monthlyPayment: Money, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.accountId = accountId; self.principalCents = principal.cents; self.interestRateBp = interestRateBp; self.termMonths = termMonths
        self.startDate = DiaCalendario.texto(startDate); self.monthlyPaymentCents = monthlyPayment.cents; self.lender = nil
    }
    public var monthlyPayment: Money { Money(cents: monthlyPaymentCents) }
}

extension FamLiability: SyncableRecord {
    public static var entityName: String { "fam_liabilities_meta" }
    public static func predicate(id: UUID) -> Predicate<FamLiability> { #Predicate<FamLiability> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FamLiability { FamLiability(id: id, ownerId: ownerId, accountId: id, principal: .zero, interestRateBp: 0, termMonths: 1, startDate: createdAt, monthlyPayment: .zero, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["accountId": jid(accountId), "principalCents": num(principalCents), "interestRateBp": .number(Double(interestRateBp)), "termMonths": .number(Double(termMonths)),
         "startDate": .string(startDate), "monthlyPaymentCents": num(monthlyPaymentCents), "lender": txt(lender)]
    }
    public func applyPayload(_ d: JSONObject) {
        accountId = uid(d["accountId"]) ?? accountId
        principalCents = ent(d["principalCents"]) ?? principalCents
        interestRateBp = ent(d["interestRateBp"]).map(Int.init) ?? interestRateBp
        termMonths = ent(d["termMonths"]).map(Int.init) ?? termMonths
        startDate = d["startDate"]?.stringValue ?? startDate
        monthlyPaymentCents = ent(d["monthlyPaymentCents"]) ?? monthlyPaymentCents
        lender = d["lender"]?.stringValue
    }
}

@Model
public final class FamInsurance {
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
    public var provider: String
    public var premiumCents: Int64
    public var cycleRaw: String
    public var renewalDate: String?
    public var coverageNotes: String?

    public init(id: UUID = .v7(), ownerId: UUID, type: InsuranceType, provider: String, premium: Money, cycle: FixedCycle, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.typeRaw = type.rawValue; self.provider = provider; self.premiumCents = premium.cents; self.cycleRaw = cycle.rawValue
        self.renewalDate = nil; self.coverageNotes = nil
    }
    public var type: InsuranceType { get { InsuranceType(rawValue: typeRaw) ?? .other } set { typeRaw = newValue.rawValue } }
    public var cycle: FixedCycle { get { FixedCycle(rawValue: cycleRaw) ?? .yearly } set { cycleRaw = newValue.rawValue } }
    public var premium: Money { Money(cents: premiumCents) }
}

extension FamInsurance: SyncableRecord {
    public static var entityName: String { "fam_insurances" }
    public static func predicate(id: UUID) -> Predicate<FamInsurance> { #Predicate<FamInsurance> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FamInsurance { FamInsurance(id: id, ownerId: ownerId, type: .other, provider: "", premium: .zero, cycle: .yearly, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["type": .string(typeRaw), "provider": .string(provider), "premiumCents": num(premiumCents), "billingCycle": .string(cycleRaw),
         "renewalDate": txt(renewalDate), "coverageNotes": txt(coverageNotes)]
    }
    public func applyPayload(_ d: JSONObject) {
        typeRaw = d["type"]?.stringValue ?? typeRaw
        provider = d["provider"]?.stringValue ?? provider
        premiumCents = ent(d["premiumCents"]) ?? premiumCents
        cycleRaw = d["billingCycle"]?.stringValue ?? cycleRaw
        renewalDate = d["renewalDate"]?.stringValue
        coverageNotes = d["coverageNotes"]?.stringValue
    }
}

@Model
public final class FamUtility {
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
    public var provider: String
    public var avgAmountCents: Int64
    public var cycleRaw: String

    public init(id: UUID = .v7(), ownerId: UUID, type: UtilityType, provider: String, average: Money, cycle: FixedCycle, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.typeRaw = type.rawValue; self.provider = provider; self.avgAmountCents = average.cents; self.cycleRaw = cycle.rawValue
    }
    public var type: UtilityType { get { UtilityType(rawValue: typeRaw) ?? .other } set { typeRaw = newValue.rawValue } }
    public var cycle: FixedCycle { get { FixedCycle(rawValue: cycleRaw) ?? .monthly } set { cycleRaw = newValue.rawValue } }
    public var average: Money { Money(cents: avgAmountCents) }
}

extension FamUtility: SyncableRecord {
    public static var entityName: String { "fam_utilities" }
    public static func predicate(id: UUID) -> Predicate<FamUtility> { #Predicate<FamUtility> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FamUtility { FamUtility(id: id, ownerId: ownerId, type: .other, provider: "", average: .zero, cycle: .monthly, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["type": .string(typeRaw), "provider": .string(provider), "avgAmountCents": num(avgAmountCents), "billingCycle": .string(cycleRaw)]
    }
    public func applyPayload(_ d: JSONObject) {
        typeRaw = d["type"]?.stringValue ?? typeRaw
        provider = d["provider"]?.stringValue ?? provider
        avgAmountCents = ent(d["avgAmountCents"]) ?? avgAmountCents
        cycleRaw = d["billingCycle"]?.stringValue ?? cycleRaw
    }
}

