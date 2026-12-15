import Foundation
import Testing
@testable import JadeUI

@Suite("Cifras y formato es_ES")
struct FigureTests {
    @Test("Separa entero y decimales con coma")
    func partes() {
        let p = FigureView.partes(Decimal(string: "1234.5")!)
        #expect(p.entero == "1234")
        #expect(p.decimales == "50")
    }

    @Test("Agrupa los miles desde cinco cifras, como es_ES")
    func miles() {
        #expect(FigureView.partes(Decimal(string: "12345.67")!).entero == "12.345")
    }

    @Test("El texto accesible lleva el importe completo y el símbolo")
    func accesible() {
        #expect(FigureView.textoCompleto(Decimal(string: "7.2")!, "€") == "7,20 €")
    }
}

@Suite("Ámbito")
struct ScopeTests {
    @Test("Hay exactamente dos ámbitos")
    func dos() { #expect(JadeScope.allCases.count == 2) }
}
