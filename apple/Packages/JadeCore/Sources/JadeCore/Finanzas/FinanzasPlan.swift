import CryptoKit
import Foundation

/// Cálculos de presupuestos, objetivos y recurrentes sobre datos ya cargados.
public enum Presupuestos {
    public struct Estado: Equatable, Sendable {
        public var presupuesto: Money      // lo previsto para el periodo (con lo arrastrado si hay «rollover»)
        public var gastado: Money
        public var restante: Money { presupuesto - gastado }
        public var excedido: Bool { gastado > presupuesto }
        /// 0…1 (se queda en 1 aunque se pase).
        public var fraccion: Double { presupuesto.cents <= 0 ? (gastado.cents > 0 ? 1 : 0) : min(1, Double(gastado.cents) / Double(presupuesto.cents)) }
    }

    /// Categoría y sus subcategorías.
    static func familia(de id: UUID, categorias: [FinCategory]) -> Set<UUID> {
        var ids: Set<UUID> = [id]
        var creciendo = true
        while creciendo {
            creciendo = false
            for c in categorias where c.parentId.map(ids.contains) == true && !ids.contains(c.id) { ids.insert(c.id); creciendo = true }
        }
        return ids
    }

    static func gastado(en ids: Set<UUID>, movimientos: [FinTransaction], prefijo: String) -> Int64 {
        movimientos.filter { $0.deletedAt == nil && !$0.isPending && $0.type == .expense && $0.date.hasPrefix(prefijo) && $0.categoryId.map(ids.contains) == true }
            .reduce(0) { $0 + $1.amountCents }
    }

    /// Estado de un presupuesto en el mes (`2026-12`) o año (`2026`) que contiene `fecha`.
    /// Con `rollover`, lo no gastado de los periodos anteriores desde `startsOn` se suma (lo gastado de más no se arrastra).
    public static func estado(_ p: FinBudget, movimientos: [FinTransaction], categorias: [FinCategory], en fecha: Date) -> Estado {
        let ids = familia(de: p.categoryId, categorias: categorias)
        let hoy = DiaCalendario.texto(fecha)
        let cal = Calendar.jade
        func prefijo(_ d: Date) -> String { p.period == .monthly ? String(DiaCalendario.texto(d).prefix(7)) : String(DiaCalendario.texto(d).prefix(4)) }
        let actual = prefijo(fecha)
        var previsto = p.amountCents
        if p.rollover, let inicio = DiaCalendario.fecha(p.startsOn) {
            var cursor = inicio
            var vueltas = 0
            while prefijo(cursor) < actual, vueltas < 600 {
                previsto += max(0, p.amountCents - gastado(en: ids, movimientos: movimientos, prefijo: prefijo(cursor)))
                cursor = cal.date(byAdding: p.period == .monthly ? .month : .year, value: 1, to: cursor) ?? fecha
                vueltas += 1
            }
        }
        _ = hoy
        return Estado(presupuesto: Money(cents: previsto), gastado: Money(cents: gastado(en: ids, movimientos: movimientos, prefijo: actual)))
    }

    /// Días que quedan del mes de `fecha` (incluido hoy).
    public static func diasRestantesDelMes(_ fecha: Date, calendario: Calendar = .jade) -> Int {
        let dias = calendario.range(of: .day, in: .month, for: fecha)?.count ?? 30
        return max(0, dias - calendario.component(.day, from: fecha) + 1)
    }
}

public enum Objetivos {
    public struct Progreso: Equatable, Sendable {
        public var ahorrado: Money
        public var meta: Money
        public var fraccion: Double { meta.cents <= 0 ? 0 : max(0, min(1, Double(ahorrado.cents) / Double(meta.cents))) }
        public var cumplido: Bool { meta.cents > 0 && ahorrado.cents >= meta.cents }
        public var falta: Money { Money(cents: max(0, meta.cents - ahorrado.cents)) }
    }

    public static func progreso(_ g: FinGoal, aportaciones: [FinGoalContribution]) -> Progreso {
        let total = aportaciones.filter { $0.deletedAt == nil && $0.goalId == g.id }.reduce(Int64(0)) { $0 + $1.amountCents }
        return Progreso(ahorrado: Money(cents: total), meta: g.target)
    }

    /// Cuánto habría que ahorrar al mes para llegar a la fecha prevista (nil si no hay fecha, ya está cumplido o la fecha pasó).
    public static func ritmoMensual(_ g: FinGoal, progreso p: Progreso, hoy: Date, calendario: Calendar = .jade) -> Money? {
        guard let fin = DiaCalendario.fecha(g.targetDate), fin > hoy, !p.cumplido else { return nil }
        let meses = max(1, calendario.dateComponents([.month], from: hoy, to: fin).month ?? 1)
        return Money(cents: (p.falta.cents + Int64(meses) - 1) / Int64(meses))
    }
}

public enum Recurrentes {
    public struct Vencimiento: Equatable, Sendable { public var regla: UUID; public var fecha: String }

    /// Ocurrencias de una regla desde su `nextDate` hasta `hasta` (incluida). Tope de 60 por pasada.
    public static func vencimientos(de r: FinRecurringRule, hasta: Date, tope: Int = 60) -> [String] {
        guard let rec = Recurrencia(r.rrule), var cursor = r.proxima else { return [] }
        let limite = DiaCalendario.texto(hasta)
        var salida: [String] = []
        while salida.count < tope {
            let t = DiaCalendario.texto(cursor)
            if t > limite { break }
            if let fin = r.endDate, t > fin { break }
            salida.append(t)
            cursor = rec.siguiente(tras: cursor, hoy: cursor)
        }
        return salida
    }

    /// Id determinista de la ocurrencia: dos iPhone que crean la misma ocurrencia generan el mismo id y el servidor no la duplica.
    public static func idOcurrencia(regla: UUID, fecha: String) -> UUID {
        let h = SHA256.hash(data: Data("jadehome.fin.recurrente|\(regla.uuidString.lowercased())|\(fecha)".utf8))
        var b = Array(h.prefix(16))
        b[6] = (b[6] & 0x0F) | 0x50
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    /// Próximo cargo previsto y su fecha, para «Próximos pagos».
    public static func proximos(_ reglas: [FinRecurringRule], limite: Int = 5) -> [FinRecurringRule] {
        reglas.filter { $0.deletedAt == nil && $0.activa }.sorted { $0.nextDate < $1.nextDate }.prefix(limite).map { $0 }
    }
}
