import Foundation
import SwiftData

// Finanzas 4B: recurrentes, presupuestos y objetivos (docs/PHASE4_PLAN.md).

private func opcional(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func opcional(_ u: UUID?) -> JSONValue { u.map { .string($0.uuidString.lowercased()) } ?? .null }
private func uuid(_ v: JSONValue?) -> UUID? { v?.stringValue.flatMap(UUID.init(uuidString:)) }
private func entero(_ v: JSONValue?) -> Int64? { v?.doubleValue.map { Int64($0) } }
private func texto(_ d: Date?) -> JSONValue { d.map { .string(ISO8601DateFormatter.conFracciones.string(from: $0)) } ?? .null }
private func fecha(_ v: JSONValue?) -> Date? {
    guard let s = v?.stringValue else { return nil }
    return ISO8601DateFormatter.conFracciones.date(from: s) ?? ISO8601DateFormatter().date(from: s)
}

public enum RecurringType: String, Codable, Sendable, CaseIterable { case income, expense, transfer }
public enum BudgetPeriod: String, Codable, Sendable, CaseIterable { case monthly, yearly }
public enum GoalStatus: String, Codable, Sendable, CaseIterable { case active, achieved, archived }

@Model
public final class FinRecurringRule {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var scopeRaw: String
    public var accountId: UUID
    public var typeRaw: String
    public var amountCents: Int64
    public var categoryId: UUID?
    public var transferAccountId: UUID?
    public var details: String?
    public var rrule: String
    public var nextDate: String
    public var autoCreate: Bool
    public var endDate: String?

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind = .personal, accountId: UUID, type: RecurringType, amount: Money, rrule: String, nextDate: Date, autoCreate: Bool = true, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.accountId = accountId; self.typeRaw = type.rawValue; self.amountCents = amount.cents
        self.categoryId = nil; self.transferAccountId = nil; self.details = nil; self.rrule = rrule; self.nextDate = DiaCalendario.texto(nextDate)
        self.autoCreate = autoCreate; self.endDate = nil
    }
    public var scope: ScopeKind { get { ScopeKind(rawValue: scopeRaw) ?? .personal } set { scopeRaw = newValue.rawValue } }
    public var type: RecurringType { get { RecurringType(rawValue: typeRaw) ?? .expense } set { typeRaw = newValue.rawValue } }
    public var amount: Money { Money(cents: amountCents) }
    public var proxima: Date? { DiaCalendario.fecha(nextDate) }
    /// Sigue viva mientras la próxima fecha no pase de la final.
    public var activa: Bool { endDate == nil || nextDate <= endDate! }
}

extension FinRecurringRule: SyncableRecord {
    public static var entityName: String { "fin_recurring_rules" }
    public static func predicate(id: UUID) -> Predicate<FinRecurringRule> { #Predicate<FinRecurringRule> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FinRecurringRule { FinRecurringRule(id: id, ownerId: ownerId, accountId: id, type: .expense, amount: .zero, rrule: "FREQ=MONTHLY", nextDate: createdAt, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["scope": .string(scopeRaw), "accountId": .string(accountId.uuidString.lowercased()), "type": .string(typeRaw), "amountCents": .number(Double(amountCents)),
         "categoryId": opcional(categoryId), "transferAccountId": opcional(transferAccountId), "description": opcional(details), "rrule": .string(rrule),
         "nextDate": .string(nextDate), "autoCreate": .bool(autoCreate), "endDate": opcional(endDate)]
    }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        accountId = uuid(d["accountId"]) ?? accountId
        typeRaw = d["type"]?.stringValue ?? typeRaw
        amountCents = entero(d["amountCents"]) ?? amountCents
        categoryId = uuid(d["categoryId"]); transferAccountId = uuid(d["transferAccountId"])
        details = d["description"]?.stringValue
        rrule = d["rrule"]?.stringValue ?? rrule
        nextDate = d["nextDate"]?.stringValue ?? nextDate
        if case .bool(let b)? = d["autoCreate"] { autoCreate = b }
        endDate = d["endDate"]?.stringValue
    }
}

@Model
public final class FinBudget {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var scopeRaw: String
    public var periodRaw: String
    public var categoryId: UUID
    public var amountCents: Int64
    public var startsOn: String
    public var rollover: Bool

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind = .personal, categoryId: UUID, period: BudgetPeriod = .monthly, amount: Money, startsOn: Date, rollover: Bool = false, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.periodRaw = period.rawValue; self.categoryId = categoryId; self.amountCents = amount.cents
        self.startsOn = DiaCalendario.texto(startsOn); self.rollover = rollover
    }
    public var scope: ScopeKind { get { ScopeKind(rawValue: scopeRaw) ?? .personal } set { scopeRaw = newValue.rawValue } }
    public var period: BudgetPeriod { get { BudgetPeriod(rawValue: periodRaw) ?? .monthly } set { periodRaw = newValue.rawValue } }
    public var amount: Money { get { Money(cents: amountCents) } set { amountCents = newValue.cents } }
}

extension FinBudget: SyncableRecord {
    public static var entityName: String { "fin_budgets" }
    public static func predicate(id: UUID) -> Predicate<FinBudget> { #Predicate<FinBudget> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FinBudget { FinBudget(id: id, ownerId: ownerId, categoryId: id, amount: .zero, startsOn: createdAt, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["scope": .string(scopeRaw), "period": .string(periodRaw), "categoryId": .string(categoryId.uuidString.lowercased()), "amountCents": .number(Double(amountCents)),
         "startsOn": .string(startsOn), "rollover": .bool(rollover)]
    }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        periodRaw = d["period"]?.stringValue ?? periodRaw
        categoryId = uuid(d["categoryId"]) ?? categoryId
        amountCents = entero(d["amountCents"]) ?? amountCents
        startsOn = d["startsOn"]?.stringValue ?? startsOn
        if case .bool(let b)? = d["rollover"] { rollover = b }
    }
}

@Model
public final class FinGoal {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var scopeRaw: String
    public var name: String
    public var targetCents: Int64
    public var targetDate: String?
    public var icon: String
    public var color: String
    public var linkedAccountId: UUID?
    public var statusRaw: String
    public var achievedAt: Date?

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind = .personal, name: String, target: Money, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.name = name; self.targetCents = target.cents; self.targetDate = nil
        self.icon = "star"; self.color = "#CDEB9B"; self.linkedAccountId = nil; self.statusRaw = GoalStatus.active.rawValue; self.achievedAt = nil
    }
    public var scope: ScopeKind { get { ScopeKind(rawValue: scopeRaw) ?? .personal } set { scopeRaw = newValue.rawValue } }
    public var status: GoalStatus { get { GoalStatus(rawValue: statusRaw) ?? .active } set { statusRaw = newValue.rawValue } }
    public var target: Money { get { Money(cents: targetCents) } set { targetCents = newValue.cents } }
}

extension FinGoal: SyncableRecord {
    public static var entityName: String { "fin_goals" }
    public static func predicate(id: UUID) -> Predicate<FinGoal> { #Predicate<FinGoal> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FinGoal { FinGoal(id: id, ownerId: ownerId, name: "", target: .zero, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["scope": .string(scopeRaw), "name": .string(name), "targetCents": .number(Double(targetCents)), "targetDate": opcional(targetDate), "icon": .string(icon),
         "color": .string(color), "linkedAccountId": opcional(linkedAccountId), "status": .string(statusRaw), "achievedAt": texto(achievedAt)]
    }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        name = d["name"]?.stringValue ?? name
        targetCents = entero(d["targetCents"]) ?? targetCents
        targetDate = d["targetDate"]?.stringValue
        icon = d["icon"]?.stringValue ?? icon
        color = d["color"]?.stringValue ?? color
        linkedAccountId = uuid(d["linkedAccountId"])
        statusRaw = d["status"]?.stringValue ?? statusRaw
        achievedAt = fecha(d["achievedAt"])
    }
}

@Model
public final class FinGoalContribution {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var scopeRaw: String
    public var goalId: UUID
    public var amountCents: Int64
    public var date: String
    public var transactionId: UUID?

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind = .personal, goalId: UUID, amount: Money, date: Date, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.goalId = goalId; self.amountCents = amount.cents; self.date = DiaCalendario.texto(date); self.transactionId = nil
    }
    public var amount: Money { Money(cents: amountCents) }
}

extension FinGoalContribution: SyncableRecord {
    public static var entityName: String { "fin_goal_contributions" }
    public static func predicate(id: UUID) -> Predicate<FinGoalContribution> { #Predicate<FinGoalContribution> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FinGoalContribution { FinGoalContribution(id: id, ownerId: ownerId, goalId: id, amount: .zero, date: createdAt, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["scope": .string(scopeRaw), "goalId": .string(goalId.uuidString.lowercased()), "amountCents": .number(Double(amountCents)), "date": .string(date), "transactionId": opcional(transactionId)]
    }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        goalId = uuid(d["goalId"]) ?? goalId
        amountCents = entero(d["amountCents"]) ?? amountCents
        date = d["date"]?.stringValue ?? date
        transactionId = uuid(d["transactionId"])
    }
}
