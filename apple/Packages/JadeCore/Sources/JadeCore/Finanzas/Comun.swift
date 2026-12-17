import Foundation
import SwiftData

/// Cálculos del dinero común. Solo leen registros familiares y no reparten ni comparan deudas.
public enum Comun {
    public struct Aportacion: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var total: Money
        /// Porcentaje entero sobre lo aportado ese mes.
        public var porcentaje: Int
    }

    /// Lo ingresado en el mes por cada integrante, en el orden de `miembros` (quien no aportó aparece a cero).
    public static func aportaciones(_ todas: [FamContribution], mes: String, miembros: [UUID]) -> [Aportacion] {
        let delMes = todas.filter { $0.deletedAt == nil && $0.date.hasPrefix(mes) }
        let total = delMes.reduce(Int64(0)) { $0 + $1.amountCents }
        return miembros.map { m in
            let suyo = delMes.filter { $0.ownerId == m }.reduce(Int64(0)) { $0 + $1.amountCents }
            let pct = total == 0 ? 0 : Int((Double(suyo) * 100 / Double(total)).rounded())
            return Aportacion(id: m, total: Money(cents: suyo), porcentaje: pct)
        }
    }

    /// Parte mensual de un pago que se hace cada varios meses (redondeada al céntimo).
    public static func alMes(_ importe: Money, cada ciclo: FixedCycle) -> Money {
        Money(cents: (importe.cents + ciclo.meses / 2) / ciclo.meses)
    }

    /// Fijos de la casa al mes: cuotas de préstamos, suministros y seguros.
    public static func fijosAlMes(prestamos: [FamLiability], suministros: [FamUtility], seguros: [FamInsurance]) -> Money {
        let p = prestamos.filter { $0.deletedAt == nil }.reduce(Money.zero) { $0 + $1.monthlyPayment }
        let u = suministros.filter { $0.deletedAt == nil }.reduce(Money.zero) { $0 + alMes($1.average, cada: $1.cycle) }
        let s = seguros.filter { $0.deletedAt == nil }.reduce(Money.zero) { $0 + alMes($1.premium, cada: $1.cycle) }
        return p + u + s
    }

    /// Lo que queda por pagar de un préstamo (el saldo de su cuenta es negativo) y el porcentaje ya amortizado.
    public static func estado(_ prestamo: FamLiability, saldo: Money) -> (pendiente: Money, amortizado: Int) {
        let pendiente = Money(cents: max(0, -saldo.cents))
        guard prestamo.principalCents > 0 else { return (pendiente, 0) }
        let pagado = max(0, prestamo.principalCents - pendiente.cents)
        return (pendiente, Int(Double(pagado) * 100 / Double(prestamo.principalCents)))
    }
}

@MainActor
public final class ComunRepository: SyncWriter {
    /// Anota una aportación a una cuenta común. Si se indica una cuenta personal, deja además la salida en ella
    /// (privada); el registro familiar no guarda de dónde salió el dinero.
    @discardableResult
    public func aportar(_ importe: Money, a comun: FinAccount, desde personal: FinAccount? = nil, notas: String? = nil, fecha: Date? = nil) throws -> FamContribution {
        guard importe.cents > 0 else { throw ErrorFinanzas.importeNoValido }
        guard comun.scope == .family, !comun.archived, comun.deletedAt == nil else { throw ErrorFinanzas.cuentaNoDisponible }
        if let personal, personal.scope != .personal || personal.ownerId != currentUserId || personal.archived { throw ErrorFinanzas.cuentaNoDisponible }
        let dia = fecha ?? now()
        let a = FamContribution(ownerId: currentUserId, toAccountId: comun.id, amount: importe, date: dia, now: now())
        a.notes = notas?.trimmingCharacters(in: .whitespacesAndNewlines).nilSiVacio
        try insertar(a)
        if let personal {
            let m = FinTransaction(ownerId: currentUserId, scope: .personal, accountId: personal.id, type: .family_contribution, amount: importe, date: dia, now: now())
            m.familyContributionId = a.id
            m.details = "Aportación a la cuenta común"
            try insertar(m)
        }
        try context.save()
        return a
    }

    /// Solo se borra lo propio; también desaparece la salida privada que la acompañaba.
    public func eliminar(_ a: FamContribution) throws {
        guard a.ownerId == currentUserId else { throw ErrorFinanzas.cuentaNoDisponible }
        let id = a.id
        for m in try context.fetch(FetchDescriptor<FinTransaction>(predicate: #Predicate { $0.familyContributionId == id && $0.deletedAt == nil })) { try borrar(m) }
        try borrar(a)
        try context.save()
    }

    /// Crea la cuenta de la hipoteca o préstamo (en negativo) y sus datos.
    @discardableResult
    public func crearPrestamo(nombre: String, principal: Money, pendiente: Money, interesBp: Int, meses: Int, inicio: Date, cuota: Money, entidad: String? = nil) throws -> FamLiability {
        let limpio = nombre.trimmingCharacters(in: .whitespaces)
        guard principal.cents > 0, pendiente.cents >= 0, meses > 0, !limpio.isEmpty else { throw ErrorFinanzas.importeNoValido }
        let c = FinAccount(ownerId: currentUserId, scope: .family, name: limpio, type: .loan, openingBalance: Money(cents: -pendiente.cents), now: now())
        c.icon = "house"
        try insertar(c)
        let p = FamLiability(ownerId: currentUserId, accountId: c.id, principal: principal, interestRateBp: interesBp, termMonths: meses, startDate: inicio, monthlyPayment: cuota, now: now())
        p.lender = entidad?.trimmingCharacters(in: .whitespaces).nilSiVacio
        try insertar(p)
        try context.save()
        return p
    }

    public func guardar(_ p: FamLiability) throws { try tocar(p); try context.save() }
    public func eliminar(_ p: FamLiability) throws { try borrar(p); try context.save() }

    @discardableResult
    public func crearSeguro(_ tipo: InsuranceType, compania: String, prima: Money, ciclo: FixedCycle, renovacion: Date? = nil) throws -> FamInsurance {
        let limpio = compania.trimmingCharacters(in: .whitespaces)
        guard prima.cents >= 0, !limpio.isEmpty else { throw ErrorFinanzas.importeNoValido }
        let s = FamInsurance(ownerId: currentUserId, type: tipo, provider: limpio, premium: prima, cycle: ciclo, now: now())
        s.renewalDate = renovacion.map(DiaCalendario.texto)
        try insertar(s)
        try context.save()
        return s
    }

    public func guardar(_ s: FamInsurance) throws { try tocar(s); try context.save() }
    public func eliminar(_ s: FamInsurance) throws { try borrar(s); try context.save() }

    @discardableResult
    public func crearSuministro(_ tipo: UtilityType, compania: String, media: Money, ciclo: FixedCycle) throws -> FamUtility {
        let limpio = compania.trimmingCharacters(in: .whitespaces)
        guard media.cents >= 0, !limpio.isEmpty else { throw ErrorFinanzas.importeNoValido }
        let u = FamUtility(ownerId: currentUserId, type: tipo, provider: limpio, average: media, cycle: ciclo, now: now())
        try insertar(u)
        try context.save()
        return u
    }

    public func guardar(_ u: FamUtility) throws { try tocar(u); try context.save() }
    public func eliminar(_ u: FamUtility) throws { try borrar(u); try context.save() }
}

private extension String {
    var nilSiVacio: String? { isEmpty ? nil : self }
}
