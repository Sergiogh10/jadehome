import Foundation
import SwiftData

// Finanzas (docs/DATA_MODEL.md §3, docs/PHASE4_PLAN.md). Cada registro es personal o familiar (en la fase 4 la app solo crea
// personales). El saldo no se guarda: se calcula con `Finanzas.saldo`. Dinero en céntimos enteros.

private func opcional(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func opcional(_ u: UUID?) -> JSONValue { u.map { .string($0.uuidString.lowercased()) } ?? .null }
private func uuid(_ v: JSONValue?) -> UUID? { v?.stringValue.flatMap(UUID.init(uuidString:)) }
private func entero(_ v: JSONValue?) -> Int64? { v?.doubleValue.map { Int64($0) } }

public enum AccountType: String, Codable, Sendable, CaseIterable {
    case checking, cash, savings, investment, fund, deposit, loan, debt, other_asset
    public var esDeuda: Bool { self == .loan || self == .debt }
}

public enum TransactionType: String, Codable, Sendable, CaseIterable { case income, expense, transfer, adjustment, family_contribution }
public enum CategoryKind: String, Codable, Sendable, CaseIterable { case income, expense }

@Model
public final class FinAccount {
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
    public var typeRaw: String
    public var institution: String?
    public var openingBalanceCents: Int64
    public var isLiability: Bool
    public var includeInNetWorth: Bool
    public var archived: Bool
    public var color: String
    public var icon: String

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind = .personal, name: String, type: AccountType, openingBalance: Money = .zero, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.name = name; self.typeRaw = type.rawValue; self.institution = nil
        self.openingBalanceCents = openingBalance.cents; self.isLiability = type.esDeuda; self.includeInNetWorth = true; self.archived = false
        self.color = "#244C3D"; self.icon = "building.columns"
    }
    public var scope: ScopeKind { get { ScopeKind(rawValue: scopeRaw) ?? .personal } set { scopeRaw = newValue.rawValue } }
    public var type: AccountType { get { AccountType(rawValue: typeRaw) ?? .checking } set { typeRaw = newValue.rawValue } }
    public var openingBalance: Money { get { Money(cents: openingBalanceCents) } set { openingBalanceCents = newValue.cents } }
}

extension FinAccount: SyncableRecord {
    public static var entityName: String { "fin_accounts" }
    public static func predicate(id: UUID) -> Predicate<FinAccount> { #Predicate<FinAccount> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FinAccount { FinAccount(id: id, ownerId: ownerId, name: "", type: .checking, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["scope": .string(scopeRaw), "name": .string(name), "type": .string(typeRaw), "institution": opcional(institution),
         "openingBalanceCents": .number(Double(openingBalanceCents)), "isLiability": .bool(isLiability), "includeInNetWorth": .bool(includeInNetWorth),
         "archived": .bool(archived), "color": .string(color), "icon": .string(icon)]
    }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        name = d["name"]?.stringValue ?? name
        typeRaw = d["type"]?.stringValue ?? typeRaw
        institution = d["institution"]?.stringValue
        openingBalanceCents = entero(d["openingBalanceCents"]) ?? openingBalanceCents
        if case .bool(let b)? = d["isLiability"] { isLiability = b }
        if case .bool(let b)? = d["includeInNetWorth"] { includeInNetWorth = b }
        if case .bool(let b)? = d["archived"] { archived = b }
        color = d["color"]?.stringValue ?? color
        icon = d["icon"]?.stringValue ?? icon
    }
}

@Model
public final class FinCategory {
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
    public var parentId: UUID?
    public var kindRaw: String
    public var color: String
    public var icon: String
    public var isSystem: Bool

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind = .personal, name: String, kind: CategoryKind, parentId: UUID? = nil, color: String = "#A8BDA9", icon: String = "tag", isSystem: Bool = false, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.name = name; self.parentId = parentId; self.kindRaw = kind.rawValue
        self.color = color; self.icon = icon; self.isSystem = isSystem
    }
    public var scope: ScopeKind { get { ScopeKind(rawValue: scopeRaw) ?? .personal } set { scopeRaw = newValue.rawValue } }
    public var kind: CategoryKind { get { CategoryKind(rawValue: kindRaw) ?? .expense } set { kindRaw = newValue.rawValue } }
}

extension FinCategory: SyncableRecord {
    public static var entityName: String { "fin_categories" }
    public static func predicate(id: UUID) -> Predicate<FinCategory> { #Predicate<FinCategory> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FinCategory { FinCategory(id: id, ownerId: ownerId, name: "", kind: .expense, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["scope": .string(scopeRaw), "name": .string(name), "parentId": opcional(parentId), "kind": .string(kindRaw),
         "color": .string(color), "icon": .string(icon), "isSystem": .bool(isSystem)]
    }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        name = d["name"]?.stringValue ?? name
        parentId = uuid(d["parentId"])
        kindRaw = d["kind"]?.stringValue ?? kindRaw
        color = d["color"]?.stringValue ?? color
        icon = d["icon"]?.stringValue ?? icon
        if case .bool(let b)? = d["isSystem"] { isSystem = b }
    }
}

@Model
public final class FinTransaction {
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
    public var adjustmentSign: String?
    public var date: String
    public var categoryId: UUID?
    public var details: String?
    public var notes: String?
    public var transferAccountId: UUID?
    public var recurringRuleId: UUID?
    public var familyContributionId: UUID?
    public var isPending: Bool

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind = .personal, accountId: UUID, type: TransactionType, amount: Money, date: Date, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.accountId = accountId; self.typeRaw = type.rawValue; self.amountCents = amount.cents
        self.adjustmentSign = nil; self.date = DiaCalendario.texto(date); self.categoryId = nil; self.details = nil; self.notes = nil
        self.transferAccountId = nil; self.recurringRuleId = nil; self.familyContributionId = nil; self.isPending = false
    }
    public var scope: ScopeKind { get { ScopeKind(rawValue: scopeRaw) ?? .personal } set { scopeRaw = newValue.rawValue } }
    public var type: TransactionType { get { TransactionType(rawValue: typeRaw) ?? .expense } set { typeRaw = newValue.rawValue } }
    public var amount: Money { Money(cents: amountCents) }
    public var day: Date? { DiaCalendario.fecha(date) }
}

extension FinTransaction: SyncableRecord {
    public static var entityName: String { "fin_transactions" }
    public static func predicate(id: UUID) -> Predicate<FinTransaction> { #Predicate<FinTransaction> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FinTransaction { FinTransaction(id: id, ownerId: ownerId, accountId: id, type: .expense, amount: .zero, date: createdAt, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["scope": .string(scopeRaw), "accountId": .string(accountId.uuidString.lowercased()), "type": .string(typeRaw), "amountCents": .number(Double(amountCents)),
         "adjustmentSign": opcional(adjustmentSign), "date": .string(date), "categoryId": opcional(categoryId), "description": opcional(details), "notes": opcional(notes),
         "transferAccountId": opcional(transferAccountId), "recurringRuleId": opcional(recurringRuleId), "familyContributionId": opcional(familyContributionId),
         "isPending": .bool(isPending)]
    }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        accountId = uuid(d["accountId"]) ?? accountId
        typeRaw = d["type"]?.stringValue ?? typeRaw
        amountCents = entero(d["amountCents"]) ?? amountCents
        adjustmentSign = d["adjustmentSign"]?.stringValue
        date = d["date"]?.stringValue ?? date
        categoryId = uuid(d["categoryId"])
        details = d["description"]?.stringValue
        notes = d["notes"]?.stringValue
        transferAccountId = uuid(d["transferAccountId"])
        recurringRuleId = uuid(d["recurringRuleId"])
        familyContributionId = uuid(d["familyContributionId"])
        if case .bool(let b)? = d["isPending"] { isPending = b }
    }
}
