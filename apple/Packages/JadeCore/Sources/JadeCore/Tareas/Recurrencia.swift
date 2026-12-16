import Foundation

/// Subconjunto de iCalendar RRULE que usa la app: `FREQ` (DAILY, WEEKLY, MONTHLY, YEARLY), `INTERVAL` y, en semanal, `BYDAY`.
/// Ejemplos: `FREQ=DAILY`, `FREQ=WEEKLY;BYDAY=MO,TH`, `FREQ=MONTHLY;INTERVAL=2`.
public struct Recurrencia: Equatable, Sendable {
    public enum Frecuencia: String, Sendable { case daily = "DAILY", weekly = "WEEKLY", monthly = "MONTHLY", yearly = "YEARLY" }

    public var frecuencia: Frecuencia
    public var intervalo: Int
    /// Días de la semana (1 = lunes … 7 = domingo). Solo en semanal.
    public var dias: Set<Int>

    public init(frecuencia: Frecuencia, intervalo: Int = 1, dias: Set<Int> = []) {
        self.frecuencia = frecuencia
        self.intervalo = max(1, intervalo)
        self.dias = dias
    }

    private static let codigos = ["MO": 1, "TU": 2, "WE": 3, "TH": 4, "FR": 5, "SA": 6, "SU": 7]

    public init?(_ rrule: String?) {
        guard let rrule, !rrule.isEmpty else { return nil }
        var f: Frecuencia?
        var n = 1
        var dias: Set<Int> = []
        for parte in rrule.split(separator: ";") {
            let kv = parte.split(separator: "=", maxSplits: 1).map(String.init)
            guard kv.count == 2 else { return nil }
            switch kv[0].uppercased() {
            case "FREQ": f = Frecuencia(rawValue: kv[1].uppercased())
            case "INTERVAL": guard let v = Int(kv[1]), v > 0 else { return nil }; n = v
            case "BYDAY":
                for c in kv[1].split(separator: ",") { guard let d = Self.codigos[c.uppercased()] else { return nil }; dias.insert(d) }
            default: continue
            }
        }
        guard let f else { return nil }
        self.init(frecuencia: f, intervalo: n, dias: f == .weekly ? dias : [])
    }

    public var rrule: String {
        var partes = ["FREQ=\(frecuencia.rawValue)"]
        if intervalo > 1 { partes.append("INTERVAL=\(intervalo)") }
        if !dias.isEmpty {
            let nombres = Self.codigos.sorted { $0.value < $1.value }.filter { dias.contains($0.value) }.map(\.key)
            partes.append("BYDAY=\(nombres.joined(separator: ","))")
        }
        return partes.joined(separator: ";")
    }

    /// Siguiente fecha de vencimiento al completar una tarea: la primera ocurrencia posterior tanto al vencimiento actual
    /// como a hoy. Así, hacerla tarde no la deja vencida otra vez, y hacerla antes no se salta la siguiente.
    public func siguiente(tras vencimiento: Date, hoy: Date, calendario: Calendar = .jade) -> Date {
        var cursor = calendario.startOfDay(for: vencimiento)
        let limite = calendario.startOfDay(for: hoy)
        // Tope de vueltas: con fechas absurdas el calendario podría no avanzar y esto no terminaría nunca.
        var vueltas = 0
        repeat {
            let siguiente = avanzar(cursor, calendario)
            vueltas += 1
            if siguiente <= cursor || vueltas > 20_000 { return max(limite, cursor).addingTimeInterval(86_400) }
            cursor = siguiente
        } while cursor <= limite
        return cursor
    }

    private func avanzar(_ d: Date, _ cal: Calendar) -> Date {
        switch frecuencia {
        case .daily: return cal.date(byAdding: .day, value: intervalo, to: d) ?? d
        case .monthly: return cal.date(byAdding: .month, value: intervalo, to: d) ?? d
        case .yearly: return cal.date(byAdding: .year, value: intervalo, to: d) ?? d
        case .weekly:
            guard !dias.isEmpty else { return cal.date(byAdding: .day, value: 7 * intervalo, to: d) ?? d }
            // Siguiente día marcado dentro de la misma semana; si no queda ninguno, el primero de la semana del intervalo siguiente.
            let hoy = Self.diaSemana(d, cal)
            if let mismo = dias.filter({ $0 > hoy }).min() { return cal.date(byAdding: .day, value: mismo - hoy, to: d) ?? d }
            let primero = dias.min() ?? 1
            return cal.date(byAdding: .day, value: 7 * intervalo - hoy + primero, to: d) ?? d
        }
    }

    /// 1 = lunes … 7 = domingo.
    static func diaSemana(_ d: Date, _ cal: Calendar) -> Int { (cal.component(.weekday, from: d) + 5) % 7 + 1 }
}

extension Calendar {
    /// Calendario de la app: gregoriano, semana que empieza en lunes.
    public static var jade: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        c.locale = Locale(identifier: "es_ES")
        return c
    }
}

public enum Turnos {
    /// Quién tiene el turno siguiente: el que va detrás de quien acaba de hacerla; si no está en la lista, el primero.
    public static func siguiente(en orden: [String], tras quien: UUID) -> String? {
        guard !orden.isEmpty else { return nil }
        let id = quien.uuidString.lowercased()
        guard let i = orden.firstIndex(where: { $0.lowercased() == id }) else { return orden.first }
        return orden[(i + 1) % orden.count]
    }
}
