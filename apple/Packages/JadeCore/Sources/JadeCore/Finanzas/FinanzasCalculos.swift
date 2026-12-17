import Foundation

/// Cálculos de finanzas sobre datos ya cargados (sin tocar la base). Todo en céntimos enteros.
public enum Finanzas {

    /// Efecto de un movimiento sobre el saldo de una cuenta concreta (0 si no la toca).
    public static func efecto(_ m: FinTransaction, en cuenta: UUID) -> Int64 {
        let a = m.amountCents
        if m.accountId == cuenta {
            switch m.type {
            case .income: return a
            case .expense, .family_contribution: return -a
            case .adjustment: return m.adjustmentSign == "minus" ? -a : a
            case .transfer: return -a
            }
        }
        if m.type == .transfer, m.transferAccountId == cuenta { return a }
        return 0
    }

    /// Saldo = saldo inicial + movimientos (+ aportaciones, en una cuenta común). Los pendientes aún no cuentan. Una deuda se guarda en negativo (lo que se debe).
    public static func saldo(de cuenta: FinAccount, movimientos: [FinTransaction], aportaciones: [FamContribution] = [], hasta: String? = nil) -> Money {
        var total = cuenta.openingBalanceCents
        for m in movimientos where m.deletedAt == nil && !m.isPending {
            if let hasta, m.date > hasta { continue }
            total += efecto(m, en: cuenta.id)
        }
        for a in aportaciones where a.deletedAt == nil && a.toAccountId == cuenta.id {
            if let hasta, a.date > hasta { continue }
            total += a.amountCents
        }
        return Money(cents: total)
    }

    /// Patrimonio neto: suma de saldos de las cuentas incluidas y no archivadas (las deudas restan al estar en negativo).
    public static func patrimonio(cuentas: [FinAccount], movimientos: [FinTransaction], hasta: String? = nil) -> Money {
        cuentas.filter { $0.deletedAt == nil && !$0.archived && $0.includeInNetWorth }
            .reduce(Money.zero) { $0 + saldo(de: $1, movimientos: movimientos, hasta: hasta) }
    }

    public struct Resumen: Equatable, Sendable {
        public var ingresos: Money
        public var gastos: Money
        public var aportaciones: Money
        public var ahorro: Money { ingresos - gastos }
    }

    /// Ingresos y gastos de un mes (`2026-12`). Las transferencias y los ajustes no son ni lo uno ni lo otro;
    /// las aportaciones a la cuenta común se cuentan aparte.
    public static func resumen(movimientos: [FinTransaction], mes: String) -> Resumen {
        var r = Resumen(ingresos: .zero, gastos: .zero, aportaciones: .zero)
        for m in movimientos where m.deletedAt == nil && !m.isPending && m.date.hasPrefix(mes) {
            switch m.type {
            case .income: r.ingresos = r.ingresos + m.amount
            case .expense: r.gastos = r.gastos + m.amount
            case .family_contribution: r.aportaciones = r.aportaciones + m.amount
            case .transfer, .adjustment: break
            }
        }
        return r
    }

    public struct GastoCategoria: Equatable, Sendable, Identifiable {
        public var id: UUID?
        public var nombre: String
        public var total: Money
        public var color: String
    }

    /// Gasto del mes por categoría; las subcategorías suman en su categoría padre. Sin categoría → «Sin categoría».
    public static func gastoPorCategoria(movimientos: [FinTransaction], categorias: [FinCategory], mes: String) -> [GastoCategoria] {
        let porId = Dictionary(uniqueKeysWithValues: categorias.map { ($0.id, $0) })
        func raiz(_ id: UUID?) -> FinCategory? {
            var actual = id.flatMap { porId[$0] }
            var saltos = 0
            while let c = actual, let p = c.parentId, let padre = porId[p], saltos < 8 { actual = padre; saltos += 1 }
            return actual
        }
        var acumulado: [UUID?: Int64] = [:]
        for m in movimientos where m.deletedAt == nil && !m.isPending && m.type == .expense && m.date.hasPrefix(mes) {
            acumulado[raiz(m.categoryId)?.id, default: 0] += m.amountCents
        }
        return acumulado.map { id, total in
            let c = id.flatMap { porId[$0] }
            return GastoCategoria(id: id, nombre: c?.name ?? "Sin categoría", total: Money(cents: total), color: c?.color ?? "#E8DCC4")
        }.sorted { $0.total > $1.total }
    }

    /// «2026-12» para una fecha.
    public static func mes(_ d: Date) -> String { String(DiaCalendario.texto(d).prefix(7)) }
}
