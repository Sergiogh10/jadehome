import Foundation
import Testing
@testable import JadeCore

@Suite("Dinero")
struct MoneyTests {
    @Test("Se guarda en céntimos enteros y se convierte a Decimal sin error de coma flotante")
    func decimal() {
        #expect(Money(cents: 1999).decimal == Decimal(string: "19.99"))
        #expect(Money(decimal: Decimal(string: "0.1")!) + Money(decimal: Decimal(string: "0.2")!) == Money(cents: 30))
    }

    @Test("Redondea al céntimo más cercano")
    func redondeo() {
        #expect(Money(decimal: Decimal(string: "1.005")!).cents == 101)
        #expect(Money(decimal: Decimal(string: "1.004")!).cents == 100)
    }

    @Test("El reparto no pierde ni inventa céntimos", arguments: [100, 101, 999, 1, 2, -101])
    func reparto(total: Int64) {
        let partes = Money(cents: total).split(into: 2)
        #expect(partes.reduce(Money.zero, +).cents == total)
        #expect(abs(partes[0].cents - partes[1].cents) <= 1)
    }

    @Test("Formato es_ES con euro y modo ocultar importes")
    func formato() {
        let texto = Money(cents: 123_450).formatted().replacingOccurrences(of: "\u{00A0}", with: " ")
        #expect(texto == "1.234,50 €") // el lienzo agrupa siempre los miles, también los de 4 cifras
        #expect(Money(cents: 1_250).formatted().replacingOccurrences(of: "\u{00A0}", with: " ") == "12,50 €")
        #expect(Money(cents: -100_000).formatted().replacingOccurrences(of: "\u{00A0}", with: " ") == "-1.000,00 €")
        #expect(Money(cents: 5).formatted().replacingOccurrences(of: "\u{00A0}", with: " ") == "0,05 €")
        #expect(Money(cents: 123_456_789).formatted().replacingOccurrences(of: "\u{00A0}", with: " ") == "1.234.567,89 €")
        #expect(Money(cents: 123_450).formatted(hidden: true) == "•••• €")
    }

    @Test("Interpreta cómo escribe una persona en España", arguments: [
        ("12,50", 1250), ("1.234,5", 123_450), ("12.5", 1250), ("1.234.567", 123_456_700), ("7 €", 700), ("-3,10", -310),
    ])
    func parseo(texto: String, esperado: Int64) {
        #expect(Money.parse(texto)?.cents == esperado)
    }

    @Test("Rechaza texto que no es un importe")
    func parseoInvalido() {
        #expect(Money.parse("") == nil)
        #expect(Money.parse("abc") == nil)
        #expect(Money.parse("12,5x") == nil)
    }
}
