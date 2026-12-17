import Foundation

/// Fronteras del mundo (Natural Earth 1:50M, dominio público) en proyección Equal Earth.
/// Las coordenadas salen normalizadas: `x` de 0 a `proporcion`, `y` de 0 (norte) a 1 (sur).
public enum MapaMundi {
    public struct Punto: Equatable, Sendable { public let x: Double; public let y: Double }
    public struct Territorio: Sendable {
        public let codigo: String
        public let anillos: [[Punto]]
        /// Área aproximada; se pinta de mayor a menor para que los enclaves queden encima.
        public let area: Double
    }

    private static let a1 = 1.340264, a2 = -0.081106, a3 = 0.000893, a4 = 0.003796
    private static let m = 3.0.squareRoot() / 2
    private static let anchoMax = Double.pi / (m * a1)
    private static let altoMax: Double = {
        let t = Double.pi / 3, t2 = t * t, t6 = t2 * t2 * t2
        return t * (a1 + a2 * t2 + t6 * (a3 + a4 * t2))
    }()
    public static let proporcion = anchoMax / altoMax

    public static func proyectar(lon: Double, lat: Double) -> Punto {
        let t = asin(m * sin(lat * .pi / 180))
        let t2 = t * t, t6 = t2 * t2 * t2
        let x = (lon * .pi / 180) * cos(t) / (m * (a1 + 3 * a2 * t2 + t6 * (7 * a3 + 9 * a4 * t2)))
        let y = t * (a1 + a2 * t2 + t6 * (a3 + a4 * t2))
        return Punto(x: (x + anchoMax) / (2 * altoMax), y: (altoMax - y) / (2 * altoMax))
    }

    public static let territorios: [Territorio] = {
        guard let url = Bundle.module.url(forResource: "mundo", withExtension: "json"), let datos = try? Data(contentsOf: url),
              let crudo = try? JSONDecoder().decode([String: [[Double]]].self, from: datos) else { return [] }
        return crudo.map { codigo, anillos in
            let proyectados = anillos.map { plano in stride(from: 0, to: plano.count - 1, by: 2).map { proyectar(lon: plano[$0], lat: plano[$0 + 1]) } }
            return Territorio(codigo: codigo, anillos: proyectados, area: proyectados.map(area).max() ?? 0)
        }
        .sorted { ($0.area, $0.codigo) > ($1.area, $1.codigo) }
    }()

    private static func area(_ anillo: [Punto]) -> Double {
        guard var anterior = anillo.last else { return 0 }
        var suma = 0.0
        for p in anillo { suma += anterior.x * p.y - p.x * anterior.y; anterior = p }
        return abs(suma) / 2
    }

    // MARK: Estado de cada país

    public enum Estado: Equatable, Sendable { case juntos, yo, pareja, proximo, sonado, ninguno }
    public enum Modo: CaseIterable, Sendable { case juntos, cadaUno, sonados }

    /// Escocia no tiene fronteras propias en el mapa: cuenta como Reino Unido.
    static func enMapa(_ codigo: String) -> String { codigo == Paises.escocia ? "GB" : codigo }

    public static func estados(modo: Modo, visitados: [PaisVisitado], sonados: [String], proximos: [String], yo: UUID) -> [String: Estado] {
        var r: [String: Estado] = [:]
        switch modo {
        case .juntos:
            for v in visitados where v.juntos { r[enMapa(v.codigo)] = .juntos }
        case .cadaUno:
            for v in visitados {
                let c = enMapa(v.codigo)
                let nuevo: Estado = v.juntos ? .juntos : (v.personas.contains(yo) ? .yo : .pareja)
                // GB y GB-SCT pueden aportar cada uno a una persona.
                if let previo = r[c], previo != nuevo { r[c] = .juntos } else { r[c] = nuevo }
            }
        case .sonados:
            for c in sonados { r[enMapa(c)] = .sonado }
        }
        if modo != .cadaUno { for c in proximos where r[enMapa(c)] != .juntos { r[enMapa(c)] = .proximo } }
        return r
    }
}
