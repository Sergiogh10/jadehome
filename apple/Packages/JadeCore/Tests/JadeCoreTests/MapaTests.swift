import Foundation
import Testing
@testable import JadeCore

@Suite("Mapa del mundo")
struct MapaTests {
    @Test("Equal Earth: centro, extremos y proporción")
    func proyeccion() {
        let centro = MapaMundi.proyectar(lon: 0, lat: 0)
        #expect(abs(centro.x - MapaMundi.proporcion / 2) < 1e-9)
        #expect(abs(centro.y - 0.5) < 1e-9)
        #expect(abs(MapaMundi.proporcion - 2.0546) < 0.001)
        #expect(abs(MapaMundi.proyectar(lon: 0, lat: 90).y) < 1e-9)
        #expect(abs(MapaMundi.proyectar(lon: -180, lat: 0).x) < 1e-9)
    }

    @Test("el recurso trae los países, con España y Japón")
    func datos() {
        let codigos = Set(MapaMundi.territorios.map(\.codigo))
        #expect(codigos.count > 200)
        #expect(codigos.isSuperset(of: ["ES", "JP", "IS", "DE", "GB", "FR", "NO"]))
        #expect(!codigos.contains("AQ"))
    }

    @Test("cada modo pinta lo suyo; Escocia cuenta como Reino Unido")
    func estados() {
        let yo = UUID(), ella = UUID()
        let visitados = [PaisVisitado(codigo: "IS", personas: [yo, ella], primeraVez: nil), PaisVisitado(codigo: "GB-SCT", personas: [ella], primeraVez: nil)]
        let juntos = MapaMundi.estados(modo: .juntos, visitados: visitados, sonados: ["DE"], proximos: ["JP"], yo: yo)
        #expect(juntos == ["IS": .juntos, "JP": .proximo])
        let cada = MapaMundi.estados(modo: .cadaUno, visitados: visitados, sonados: ["DE"], proximos: ["JP"], yo: yo)
        #expect(cada == ["IS": .juntos, "GB": .pareja])
        #expect(MapaMundi.estados(modo: .sonados, visitados: visitados, sonados: ["DE"], proximos: [], yo: yo) == ["DE": .sonado])
    }
}
