import Foundation

/// Dinero como céntimos enteros (`Int64`); se muestra con `Decimal`. Nunca `Double`.
public struct Money: Hashable, Comparable, Sendable, Codable {
    public let cents: Int64

    public init(cents: Int64) { self.cents = cents }

    /// Redondea al céntimo más cercano (mitad hacia arriba, en valor absoluto).
    public init(decimal: Decimal) {
        var valor = decimal * 100
        var redondeado = Decimal()
        NSDecimalRound(&redondeado, &valor, 0, .plain)
        self.cents = Int64(truncating: redondeado as NSDecimalNumber)
    }

    public var decimal: Decimal { Decimal(cents) / 100 }

    public static let zero = Money(cents: 0)
    public static func + (a: Money, b: Money) -> Money { Money(cents: a.cents + b.cents) }
    public static func - (a: Money, b: Money) -> Money { Money(cents: a.cents - b.cents) }
    public static prefix func - (a: Money) -> Money { Money(cents: -a.cents) }
    public static func < (a: Money, b: Money) -> Bool { a.cents < b.cents }

    /// Reparte en `partes` sin perder céntimos: los sobrantes van a las primeras partes.
    public func split(into partes: Int) -> [Money] {
        precondition(partes > 0, "Se necesita al menos una parte")
        let base = cents / Int64(partes)
        let resto = Int(abs(cents) % Int64(partes))
        let signo: Int64 = cents < 0 ? -1 : 1
        return (0..<partes).map { Money(cents: base + (($0 < resto) ? signo : 0)) }
    }

    /// «1.234,50 €» (es_ES, euro). Con `hidden`, «•••• €» para el modo «ocultar importes».
    public func formatted(hidden: Bool = false) -> String {
        hidden ? "•••• €" : Self.formatoEuro.string(from: decimal as NSDecimalNumber) ?? "0,00 €"
    }

    /// Interpreta «12,50», «1.234,5» o «12.5» como lo escribiría una persona en España.
    public static func parse(_ texto: String) -> Money? {
        var t = texto.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "€", with: "").trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        if t.contains(",") {
            t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        } else if t.filter({ $0 == "." }).count > 1 {
            t = t.replacingOccurrences(of: ".", with: "")
        }
        guard let d = Decimal(string: t, locale: Locale(identifier: "en_US")), t.allSatisfy({ "-0123456789.".contains($0) }) else { return nil }
        return Money(decimal: d)
    }

    private static let formatoEuro: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.numberStyle = .currency
        f.currencyCode = "EUR"
        return f
    }()
}
