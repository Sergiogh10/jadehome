import Testing
@testable import JadeUI

@Suite("Arte del lienzo")
struct LienzoTests {
    @Test("están los 18 parches entregados y las 12 medallas, con trazos que dibujan algo")
    func arte() {
        #expect(Parches.entregados.parches.count == 18)
        #expect(Parches.entregados.medallas.count == 12)
        for arte in Array(Parches.entregados.parches.values) + Array(Parches.entregados.medallas.values) {
            #expect(!arte.forma.path.isEmpty)
            #expect(!arte.capas.isEmpty)
            for capa in arte.capas { #expect(!capa.figura.path.isEmpty) }
        }
        for clave in ["first_country_together", "aurora", "big_five", "first_dive", "altitude_4000"] { #expect(Parches.medalla(clave) != nil) }
    }
}
