import Foundation
import SwiftData

private func opc(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func uid(_ v: JSONValue?) -> UUID? { v?.stringValue.flatMap(UUID.init(uuidString:)) }
private func ent(_ v: JSONValue?) -> Int64? { v?.doubleValue.map { Int64($0) } }
private func jid(_ u: UUID?) -> JSONValue { u.map { .string($0.uuidString.lowercased()) } ?? .null }

public enum BillingCycle: String, Codable, Sendable, CaseIterable { case weekly, monthly, quarterly, yearly }
public enum SubscriptionStatus: String, Codable, Sendable, CaseIterable { case active, trial, paused, cancelled }

@Model
public final class FinValuation {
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
    public var date: String
    public var valueCents: Int64

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind = .personal, accountId: UUID, date: Date, value: Money, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.accountId = accountId; self.date = DiaCalendario.texto(date); self.valueCents = value.cents
    }
    public var scope: ScopeKind { ScopeKind(rawValue: scopeRaw) ?? .personal }
    public var value: Money { Money(cents: valueCents) }
}

extension FinValuation: SyncableRecord {
    public static var entityName: String { "fin_valuations" }
    public static func predicate(id: UUID) -> Predicate<FinValuation> { #Predicate<FinValuation> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> FinValuation { FinValuation(id: id, ownerId: ownerId, accountId: id, date: createdAt, value: .zero, now: createdAt) }
    public func syncPayload() -> JSONObject { ["scope": .string(scopeRaw), "accountId": .string(accountId.uuidString.lowercased()), "date": .string(date), "valueCents": .number(Double(valueCents))] }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        accountId = uid(d["accountId"]) ?? accountId
        date = d["date"]?.stringValue ?? date
        valueCents = ent(d["valueCents"]) ?? valueCents
    }
}

@Model
public final class Subscription {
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
    public var amountCents: Int64
    public var cycleRaw: String
    public var nextRenewal: String
    public var paymentAccountId: UUID?
    public var paymentMethodLabel: String?
    public var categoryId: UUID?
    public var statusRaw: String
    public var trialEndsOn: String?
    public var manageUrl: String?
    public var remindDaysBefore: Int
    public var notes: String?

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind = .personal, name: String, amount: Money, cycle: BillingCycle = .monthly, nextRenewal: Date, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.name = name; self.amountCents = amount.cents; self.cycleRaw = cycle.rawValue
        self.nextRenewal = DiaCalendario.texto(nextRenewal); self.paymentAccountId = nil; self.paymentMethodLabel = nil; self.categoryId = nil
        self.statusRaw = SubscriptionStatus.active.rawValue; self.trialEndsOn = nil; self.manageUrl = nil; self.remindDaysBefore = 3; self.notes = nil
    }
    public var scope: ScopeKind { ScopeKind(rawValue: scopeRaw) ?? .personal }
    public var cycle: BillingCycle { get { BillingCycle(rawValue: cycleRaw) ?? .monthly } set { cycleRaw = newValue.rawValue } }
    public var status: SubscriptionStatus { get { SubscriptionStatus(rawValue: statusRaw) ?? .active } set { statusRaw = newValue.rawValue } }
    public var amount: Money { get { Money(cents: amountCents) } set { amountCents = newValue.cents } }
}

extension Subscription: SyncableRecord {
    public static var entityName: String { "subscriptions" }
    public static func predicate(id: UUID) -> Predicate<Subscription> { #Predicate<Subscription> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Subscription { Subscription(id: id, ownerId: ownerId, name: "", amount: .zero, nextRenewal: createdAt, now: createdAt) }
    public func syncPayload() -> JSONObject {
        ["scope": .string(scopeRaw), "name": .string(name), "amountCents": .number(Double(amountCents)), "billingCycle": .string(cycleRaw), "nextRenewal": .string(nextRenewal),
         "paymentAccountId": jid(paymentAccountId), "paymentMethodLabel": opc(paymentMethodLabel), "categoryId": jid(categoryId), "status": .string(statusRaw),
         "trialEndsOn": opc(trialEndsOn), "manageUrl": opc(manageUrl), "remindDaysBefore": .number(Double(remindDaysBefore)), "notes": opc(notes)]
    }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        name = d["name"]?.stringValue ?? name
        amountCents = ent(d["amountCents"]) ?? amountCents
        cycleRaw = d["billingCycle"]?.stringValue ?? cycleRaw
        nextRenewal = d["nextRenewal"]?.stringValue ?? nextRenewal
        paymentAccountId = uid(d["paymentAccountId"]); paymentMethodLabel = d["paymentMethodLabel"]?.stringValue; categoryId = uid(d["categoryId"])
        statusRaw = d["status"]?.stringValue ?? statusRaw
        trialEndsOn = d["trialEndsOn"]?.stringValue; manageUrl = d["manageUrl"]?.stringValue
        remindDaysBefore = ent(d["remindDaysBefore"]).map(Int.init) ?? remindDaysBefore
        notes = d["notes"]?.stringValue
    }
}

@Model
public final class SubscriptionPrice {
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
    public var subscriptionId: UUID
    public var amountCents: Int64
    public var effectiveFrom: String

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind = .personal, subscriptionId: UUID, amount: Money, effectiveFrom: Date, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.subscriptionId = subscriptionId; self.amountCents = amount.cents; self.effectiveFrom = DiaCalendario.texto(effectiveFrom)
    }
    public var amount: Money { Money(cents: amountCents) }
}

extension SubscriptionPrice: SyncableRecord {
    public static var entityName: String { "subscription_price_history" }
    public static func predicate(id: UUID) -> Predicate<SubscriptionPrice> { #Predicate<SubscriptionPrice> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> SubscriptionPrice { SubscriptionPrice(id: id, ownerId: ownerId, subscriptionId: id, amount: .zero, effectiveFrom: createdAt, now: createdAt) }
    public func syncPayload() -> JSONObject { ["scope": .string(scopeRaw), "subscriptionId": .string(subscriptionId.uuidString.lowercased()), "amountCents": .number(Double(amountCents)), "effectiveFrom": .string(effectiveFrom)] }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        subscriptionId = uid(d["subscriptionId"]) ?? subscriptionId
        amountCents = ent(d["amountCents"]) ?? amountCents
        effectiveFrom = d["effectiveFrom"]?.stringValue ?? effectiveFrom
    }
}

// MARK: Cálculos

public enum Suscripciones {
    /// Coste mensual equivalente (semanal ×52/12, trimestral /3, anual /12), redondeado al céntimo.
    public static func mensual(_ s: Subscription) -> Money {
        let c = Decimal(s.amountCents)
        let m: Decimal
        switch s.cycle {
        case .weekly: m = c * 52 / 12
        case .monthly: m = c
        case .quarterly: m = c / 3
        case .yearly: m = c / 12
        }
        var r = m, redondeado = Decimal()
        NSDecimalRound(&redondeado, &r, 0, .plain)
        return Money(cents: NSDecimalNumber(decimal: redondeado).int64Value)
    }

    public static func cuentaParaTotal(_ s: Subscription) -> Bool { s.deletedAt == nil && (s.status == .active || s.status == .trial) }

    public static func totalMensual(_ subs: [Subscription]) -> Money { subs.filter(cuentaParaTotal).reduce(Money.zero) { $0 + mensual($1) } }
    public static func totalAnual(_ subs: [Subscription]) -> Money { Money(cents: totalMensual(subs).cents * 12) }

    /// Fecha siguiente a `desde` según el ciclo.
    public static func siguiente(_ desde: Date, ciclo: BillingCycle, calendario: Calendar = .jade) -> Date {
        let (comp, n): (Calendar.Component, Int) = { switch ciclo { case .weekly: (.day, 7); case .monthly: (.month, 1); case .quarterly: (.month, 3); case .yearly: (.year, 1) } }()
        return calendario.date(byAdding: comp, value: n, to: desde) ?? desde
    }

    public static func dias(hasta fecha: String, desde hoy: Date, calendario: Calendar = .jade) -> Int? {
        guard let f = DiaCalendario.fecha(fecha) else { return nil }
        return calendario.dateComponents([.day], from: calendario.startOfDay(for: hoy), to: calendario.startOfDay(for: f)).day
    }

    /// Las que hay que avisar: activas o en prueba, con la renovación (o fin de prueba) dentro de su margen.
    public static func avisos(_ subs: [Subscription], hoy: Date) -> [Subscription] {
        subs.filter { s in
            guard s.deletedAt == nil, s.status == .active || s.status == .trial else { return false }
            let objetivo = s.status == .trial ? (s.trialEndsOn ?? s.nextRenewal) : s.nextRenewal
            guard let d = dias(hasta: objetivo, desde: hoy) else { return false }
            return d >= 0 && d <= s.remindDaysBefore
        }.sorted { $0.nextRenewal < $1.nextRenewal }
    }

    public static func proximas(_ subs: [Subscription], limite: Int = 5) -> [Subscription] {
        subs.filter { $0.deletedAt == nil && $0.status != .cancelled && $0.status != .paused }.sorted { $0.nextRenewal < $1.nextRenewal }.prefix(limite).map { $0 }
    }

    /// Del más antiguo al más reciente; dos cambios el mismo día se ordenan por cuándo se apuntaron.
    public static func ordenado(_ historial: [SubscriptionPrice]) -> [SubscriptionPrice] {
        historial.filter { $0.deletedAt == nil }.sorted { ($0.effectiveFrom, $0.createdAt) < ($1.effectiveFrom, $1.createdAt) }
    }

    /// Variación del último cambio de precio respecto al anterior (para «Ha subido 2 €»).
    public static func ultimoCambio(_ historial: [SubscriptionPrice]) -> (antes: Money, ahora: Money)? {
        let h = ordenado(historial)
        guard h.count >= 2 else { return nil }
        return (h[h.count - 2].amount, h[h.count - 1].amount)
    }
}

extension Finanzas {
    /// Valor de una cuenta en una fecha: si tiene valoraciones, la última hasta esa fecha; si no, el saldo por movimientos.
    public static func valor(de cuenta: FinAccount, movimientos: [FinTransaction], valoraciones: [FinValuation], hasta: String) -> Money {
        let vs = valoraciones.filter { $0.deletedAt == nil && $0.accountId == cuenta.id && $0.date <= hasta }.sorted { $0.date < $1.date }
        if let v = vs.last { return v.value }
        return saldo(de: cuenta, movimientos: movimientos, hasta: hasta)
    }

    public static func patrimonio(cuentas: [FinAccount], movimientos: [FinTransaction], valoraciones: [FinValuation], hasta: String) -> Money {
        cuentas.filter { $0.deletedAt == nil && !$0.archived && $0.includeInNetWorth }
            .reduce(Money.zero) { $0 + valor(de: $1, movimientos: movimientos, valoraciones: valoraciones, hasta: hasta) }
    }

    public struct PuntoPatrimonio: Equatable, Sendable, Identifiable {
        public var mes: String   // «2026-12»
        public var fecha: Date   // último día contado del mes
        public var valor: Money
        public var id: String { mes }
    }

    /// Patrimonio al final de cada uno de los últimos `meses` meses (el actual, hasta hoy).
    public static func evolucionPatrimonio(cuentas: [FinAccount], movimientos: [FinTransaction], valoraciones: [FinValuation], meses: Int = 12, hoy: Date, calendario: Calendar = .jade) -> [PuntoPatrimonio] {
        guard meses > 0 else { return [] }
        return (0..<meses).reversed().compactMap { atras in
            guard let ini = calendario.date(byAdding: .month, value: -atras, to: calendario.dateInterval(of: .month, for: hoy)?.start ?? hoy),
                  let fin = calendario.dateInterval(of: .month, for: ini)?.end.addingTimeInterval(-1) else { return nil }
            let corte = min(fin, hoy)
            return PuntoPatrimonio(mes: mes(ini), fecha: corte, valor: patrimonio(cuentas: cuentas, movimientos: movimientos, valoraciones: valoraciones, hasta: DiaCalendario.texto(corte)))
        }
    }

    public struct IngresoGastoMes: Equatable, Sendable, Identifiable {
        public var mes: String
        public var ingresos: Money
        public var gastos: Money
        public var id: String { mes }
    }

    public static func ingresosGastosPorMes(movimientos: [FinTransaction], meses: Int = 6, hoy: Date, calendario: Calendar = .jade) -> [IngresoGastoMes] {
        guard meses > 0 else { return [] }
        return (0..<meses).reversed().compactMap { atras in
            guard let ini = calendario.date(byAdding: .month, value: -atras, to: calendario.dateInterval(of: .month, for: hoy)?.start ?? hoy) else { return nil }
            let m = mes(ini); let r = resumen(movimientos: movimientos, mes: m)
            return IngresoGastoMes(mes: m, ingresos: r.ingresos, gastos: r.gastos)
        }
    }
}

// MARK: Repositorio

@MainActor
public final class SuscripcionesRepository: SyncWriter {
    /// Registra el valor de una cuenta ese día; si ya había una valoración ese día, la sustituye.
    @discardableResult
    public func valorar(_ cuenta: FinAccount, valor: Money, fecha: Date? = nil) throws -> FinValuation {
        guard valor.cents >= 0 else { throw ErrorFinanzas.importeNoValido }
        let dia = DiaCalendario.texto(fecha ?? now()); let cid = cuenta.id
        if let v = try context.fetch(FetchDescriptor<FinValuation>(predicate: #Predicate { $0.accountId == cid && $0.date == dia && $0.deletedAt == nil })).first {
            v.valueCents = valor.cents; try tocar(v); try context.save(); return v
        }
        let v = FinValuation(ownerId: currentUserId, scope: cuenta.scope, accountId: cuenta.id, date: fecha ?? now(), value: valor, now: now())
        try insertar(v); try context.save(); return v
    }

    public func valoraciones() throws -> [FinValuation] {
        try context.fetch(FetchDescriptor<FinValuation>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.date)]))
    }

    @discardableResult
    public func crear(nombre: String, importe: Money, ciclo: BillingCycle, proximaRenovacion: Date, ambito: ScopeKind = .personal, cuenta: FinAccount? = nil, prueba hasta: Date? = nil) throws -> Subscription {
        guard importe.cents >= 0, !nombre.trimmingCharacters(in: .whitespaces).isEmpty else { throw ErrorFinanzas.importeNoValido }
        if let cuenta, cuenta.scope != ambito { throw ErrorFinanzas.cuentaNoDisponible }
        let s = Subscription(ownerId: currentUserId, scope: ambito, name: nombre.trimmingCharacters(in: .whitespaces), amount: importe, cycle: ciclo, nextRenewal: proximaRenovacion, now: now())
        s.paymentAccountId = cuenta?.id
        if let hasta { s.status = .trial; s.trialEndsOn = DiaCalendario.texto(hasta) }
        try insertar(s)
        try insertar(SubscriptionPrice(ownerId: currentUserId, scope: ambito, subscriptionId: s.id, amount: importe, effectiveFrom: now(), now: now()))
        try context.save()
        return s
    }

    public func guardar(_ s: Subscription) throws { try tocar(s); try context.save() }

    /// Cambia el precio y deja constancia en el historial (si de verdad cambia).
    public func cambiarPrecio(_ s: Subscription, a nuevo: Money, desde: Date? = nil) throws {
        guard nuevo.cents >= 0 else { throw ErrorFinanzas.importeNoValido }
        guard nuevo.cents != s.amountCents else { return }
        s.amount = nuevo; try tocar(s)
        try insertar(SubscriptionPrice(ownerId: currentUserId, scope: s.scope, subscriptionId: s.id, amount: nuevo, effectiveFrom: desde ?? now(), now: now()))
        try context.save()
    }

    public func cambiarEstado(_ s: Subscription, a estado: SubscriptionStatus) throws {
        s.status = estado
        if estado != .trial { s.trialEndsOn = nil }
        try tocar(s); try context.save()
    }

    /// Da la renovación por cobrada y pasa a la siguiente (una prueba que llega a su fin se convierte en activa).
    public func renovar(_ s: Subscription) throws {
        guard let d = DiaCalendario.fecha(s.nextRenewal) else { return }
        s.nextRenewal = DiaCalendario.texto(Suscripciones.siguiente(d, ciclo: s.cycle))
        if s.status == .trial { s.status = .active; s.trialEndsOn = nil }
        try tocar(s); try context.save()
    }

    public func eliminar(_ s: Subscription) throws {
        let sid = s.id
        for p in try context.fetch(FetchDescriptor<SubscriptionPrice>(predicate: #Predicate { $0.subscriptionId == sid && $0.deletedAt == nil })) { try borrar(p) }
        try borrar(s); try context.save()
    }

    public func suscripciones() throws -> [Subscription] {
        try context.fetch(FetchDescriptor<Subscription>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.nextRenewal)]))
    }

    public func historial(de s: Subscription) throws -> [SubscriptionPrice] {
        let sid = s.id
        return try context.fetch(FetchDescriptor<SubscriptionPrice>(predicate: #Predicate { $0.subscriptionId == sid && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.effectiveFrom)]))
    }
}

extension Suscripciones {
    public static let prefijoAviso = "sub."

    /// Avisos locales de renovación (o fin de prueba): `remindDaysBefore` días antes, a las 10:00.
    /// El texto lo pone quien llama y es genérico: en la pantalla bloqueada no sale ni el nombre ni el importe.
    /// El id lleva la fecha, así que si la renovación cambia, el aviso antiguo se quita y se programa el nuevo.
    public static func recordatorios(_ subs: [Subscription], titulo: String, cuerpo: String, calendario: Calendar = .jade) -> [ReminderItem] {
        subs.compactMap { s in
            guard s.deletedAt == nil, s.status == .active || s.status == .trial else { return nil }
            let objetivo = s.status == .trial ? (s.trialEndsOn ?? s.nextRenewal) : s.nextRenewal
            guard let dia = DiaCalendario.fecha(objetivo),
                  let antes = calendario.date(byAdding: .day, value: -s.remindDaysBefore, to: dia),
                  let hora = calendario.date(bySettingHour: 10, minute: 0, second: 0, of: antes) else { return nil }
            return ReminderItem(id: "\(prefijoAviso)\(s.id.uuidString.lowercased()).\(objetivo).\(s.remindDaysBefore)", fireDate: hora, title: titulo, body: cuerpo)
        }
    }

    /// Qué parte del gasto mensual se lleva cada suscripción, de mayor a menor (para la barra de reparto).
    public static func reparto(_ subs: [Subscription]) -> [(suscripcion: Subscription, fraccion: Double)] {
        let total = totalMensual(subs).cents
        guard total > 0 else { return [] }
        return subs.filter(cuentaParaTotal).map { ($0, Double(mensual($0).cents) / Double(total)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
    }
}

extension Finanzas {
    /// Patrimonio al cierre de cada año (el actual, hasta hoy), desde el primer año con datos y como mucho `maximo`.
    public static func evolucionAnual(cuentas: [FinAccount], movimientos: [FinTransaction], valoraciones: [FinValuation], maximo: Int = 5, hoy: Date, calendario: Calendar = .jade) -> [PuntoPatrimonio] {
        let actual = calendario.component(.year, from: hoy)
        let fechas = movimientos.filter { $0.deletedAt == nil }.map(\.date) + valoraciones.filter { $0.deletedAt == nil }.map(\.date)
        let primero = fechas.min().flatMap { Int($0.prefix(4)) } ?? actual
        let desde = max(primero, actual - maximo + 1)
        return (min(desde, actual)...actual).compactMap { año in
            let corte = año == actual ? hoy : calendario.date(from: DateComponents(year: año, month: 12, day: 31, hour: 12)) ?? hoy
            return PuntoPatrimonio(mes: String(año), fecha: corte, valor: patrimonio(cuentas: cuentas, movimientos: movimientos, valoraciones: valoraciones, hasta: DiaCalendario.texto(corte)))
        }
    }
}
