import Testing
@testable import JadeUI

@Suite("Tokens de diseño")
struct JadeMetricsTests {
    @Test("La sombra de tarjeta es de 5 pt y baja 4 pt al pulsar, dejando 1 pt")
    func pressRestante() {
        #expect(JadeMetrics.shadowOffsetCard - JadeMetrics.pressTravel == 1)
    }

    @Test("El botón respeta la altura y el área táctil mínimas")
    func alturaBoton() {
        #expect(JadeMetrics.buttonHeight >= JadeMetrics.minTapTarget)
    }
}
