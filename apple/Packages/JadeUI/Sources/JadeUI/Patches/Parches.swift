import Foundation
import SwiftUI

/// Dibujos de los parches, tal como están en el lienzo. El resto de países usa una plantilla con un paisaje.
enum Parches {
    enum Figura: Sendable {
        case circulo
        case trazo(String)
        case elipse(CGRect)

        var path: Path {
            switch self {
            case .circulo: Path(ellipseIn: CGRect(x: 4, y: 4, width: 112, height: 112))
            case .trazo(let d): TrazoSVG.path(d)
            case .elipse(let r): Path(ellipseIn: r)
            }
        }
    }

    struct Capa: Sendable {
        let figura: Figura
        let color: UInt32
        let opacidad: Double

        static func p(_ d: String, _ color: UInt32, _ opacidad: Double = 1) -> Capa { Capa(figura: .trazo(d), color: color, opacidad: opacidad) }
        static func e(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: UInt32, _ opacidad: Double = 1) -> Capa {
            Capa(figura: .elipse(CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)), color: color, opacidad: opacidad)
        }
    }

    struct Arte: Sendable {
        let forma: Figura
        let fondo: UInt32
        let costura: UInt32
        let capas: [Capa]
    }

    static func arte(_ codigo: String) -> Arte { delLienzo[codigo] ?? entregados.parches[codigo] ?? plantilla(codigo) }

    static func medalla(_ clave: String) -> Arte? { entregados.medallas[clave] }

    // MARK: Parches y medallas convertidos del lienzo (`Resources/lienzo.json`)

    private struct Forma: Decodable {
        let d: String?
        let e: [CGFloat]?
        var figura: Figura {
            if let e, e.count == 4 { .elipse(CGRect(x: e[0] - e[2], y: e[1] - e[3], width: e[2] * 2, height: e[3] * 2)) }
            else { .trazo(d ?? "") }
        }
    }

    private struct Entrada: Decodable {
        struct CapaDatos: Decodable {
            let d: String?
            let e: [CGFloat]?
            let f: UInt32
            let o: Double?
        }
        let forma: Forma
        let fondo: UInt32
        let costura: UInt32
        let capas: [CapaDatos]
        var arte: Arte {
            Arte(forma: forma.figura, fondo: fondo, costura: costura, capas: capas.map { Capa(figura: Forma(d: $0.d, e: $0.e).figura, color: $0.f, opacidad: $0.o ?? 1) })
        }
    }

    static let entregados: (parches: [String: Arte], medallas: [String: Arte]) = {
        struct Fichero: Decodable { let parches: [String: Entrada]; let medallas: [String: Entrada] }
        guard let url = Bundle.module.url(forResource: "lienzo", withExtension: "json"), let datos = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(Fichero.self, from: datos) else { return ([:], [:]) }
        return (f.parches.mapValues(\.arte), f.medallas.mapValues(\.arte))
    }()

    /// Forma y colores salen del código: cada país tiene siempre el mismo parche.
    private static func plantilla(_ codigo: String) -> Arte {
        let n = codigo.unicodeScalars.reduce(0) { $0 * 31 + Int($1.value) }
        let formas: [Figura] = [.circulo, .trazo("M60 4 L110 17 V58 C110 88 88 106 60 116 C32 106 10 88 10 58 V17 Z"), .trazo("M60 4 L109 32 V88 L60 116 L11 88 V32 Z"), .trazo("M26 4 H94 Q116 4 116 26 V94 Q116 116 94 116 H26 Q4 116 4 94 V26 Q4 4 26 4 Z"), .trazo("M8 116 V58 C8 29.3 31.3 6 60 6 C88.7 6 112 29.3 112 58 V116 Z")]
        let cielos: [(UInt32, UInt32)] = [(0xB4CEDA, 0x1D2420), (0xF0B89E, 0x1D2420), (0xF8E9D6, 0x8E5642), (0xCDEB9B, 0x1D2420), (0xE9BFCB, 0x1D2420), (0xF2C85B, 0x1D2420)]
        let montes: [(UInt32, UInt32)] = [(0x6E8C72, 0x47866D), (0x5D7D8A, 0x3F5C68), (0xE0B07A, 0xC98B55), (0x9A7BA0, 0x6E8C72)]
        let cielo = cielos[n % cielos.count], monte = montes[(n / 7) % montes.count]
        return Arte(forma: formas[(n / 3) % formas.count], fondo: cielo.0, costura: cielo.1, capas: [
            .e(n.isMultiple(of: 2) ? 36 : 84, 32, 12, 12, 0xFFF7E6),
            .p("M-4 74 Q30 44 64 70 T124 62 V124 H-4 Z", monte.0),
            .p("M-4 90 Q40 72 80 88 T124 84 V124 H-4 Z", monte.1),
        ])
    }

    private static let delLienzo: [String: Arte] = [
        "JP": Arte(forma: .circulo, fondo: 0xF8E9D6, costura: 0x8E5642, capas: [
            .e(60, 40, 15, 15, 0xC8553D),
            .p("M-4 98 L42 52 Q60 40 78 52 L124 98 Z", 0x3F5C68),
            .p("M42 52 Q60 40 78 52 L71 60 L64 55 L58 62 L52 56 L47 60 Z", 0xFFFDF8),
            .p("M-4 86 Q20 80 40 86 T80 86 T124 86 V124 H-4 Z", 0xE9BFCB),
            .e(26, 78, 3, 3, 0xC8553D),
            .e(92, 76, 3, 3, 0xC8553D)]),
        "ID": Arte(forma: .trazo("M60 4 L109 32 V88 L60 116 L11 88 V32 Z"), fondo: 0xF0B89E, costura: 0xFFF7E6, capas: [
            .e(84, 30, 10, 10, 0xF2C85B),
            .e(56, 26, 7, 7, 0xD9CFC4, 0.9),
            .e(64, 18, 6, 6, 0xD9CFC4, 0.8),
            .e(52, 14, 4, 4, 0xD9CFC4, 0.7),
            .p("M14 92 L48 40 L66 40 L106 92 Z", 0x6E4B3A),
            .p("M48 40 L66 40 L60 52 L54 48 Z", 0xC8553D),
            .p("M-4 90 Q30 80 60 90 T124 88 V124 H-4 Z", 0x47866D),
            .e(28, 66, 12, 4, 0x244C3D),
            .e(36, 60, 10, 3.5, 0x244C3D),
            .p("M27 66 L24 94 L28 94 L31 66 Z", 0x6E4B3A)]),
        "CR": Arte(forma: .trazo("M60 4 L110 17 V58 C110 88 88 106 60 116 C32 106 10 88 10 58 V17 Z"), fondo: 0x47866D, costura: 0xCDEB9B, capas: [
            .e(20, 30, 22, 10, 0x244C3D),
            .e(100, 40, 24, 10, 0x244C3D),
            .e(14, 74, 20, 9, 0x244C3D),
            .e(56, 66, 18, 24, 0x1D2420),
            .e(58, 60, 10, 12, 0xFFF7E6),
            .p("M62 44 Q100 38 104 52 Q90 58 64 56 Z", 0xF2A541),
            .p("M64 46 Q92 44 102 50 L100 52 Q88 50 64 52 Z", 0xC8553D),
            .e(58, 46, 3, 3, 0x1D2420),
            .e(58, 46, 5.5, 5.5, 0xB4CEDA, 0.9),
            .e(58, 46, 2.6, 2.6, 0x1D2420),
            .p("M30 92 Q60 80 92 92 L92 98 L30 98 Z", 0x6E4B3A)]),
        "MA": Arte(forma: .trazo("M8 116 V58 C8 29.3 31.3 6 60 6 C88.7 6 112 29.3 112 58 V116 Z"), fondo: 0xF0B89E, costura: 0xFFF7E6, capas: [
            .e(80, 34, 12, 12, 0xF2C85B),
            .e(30, 22, 1.6, 1.6, 0xFFF7E6),
            .e(44, 34, 1.2, 1.2, 0xFFF7E6),
            .e(98, 60, 1.2, 1.2, 0xFFF7E6),
            .p("M-4 76 Q30 56 64 74 T124 70 V124 H-4 Z", 0xE0B07A),
            .p("M-4 92 Q40 74 80 90 T124 86 V124 H-4 Z", 0xC98B55),
            .p("M40 74 q4 -8 8 -2 q2 -6 6 0 l2 8 h-18 z", 0x6E4B3A)]),
        "MX": Arte(forma: .trazo("M26 4 H94 Q116 4 116 26 V94 Q116 116 94 116 H26 Q4 116 4 94 V26 Q4 4 26 4 Z"), fondo: 0xF2C85B, costura: 0x1D2420, capas: [
            .e(92, 26, 11, 11, 0xF0B89E),
            .p("M52 88 V36 Q52 28 60 28 Q68 28 68 36 V88 Z", 0x47866D),
            .p("M52 62 H40 Q34 62 34 56 V44 Q34 40 38 40 Q42 40 42 44 V54 H52 Z", 0x47866D),
            .p("M68 54 H78 V42 Q78 38 82 38 Q86 38 86 42 V54 Q86 62 78 62 H68 Z", 0x47866D),
            .p("M-4 86 Q14 80 30 86 T62 86 T94 86 T124 86 V124 H-4 Z", 0x5D7D8A),
            .e(30, 98, 7, 3.5, 0xF2A541),
            .p("M36 98 L42 94 L42 102 Z", 0xF2A541),
            .e(84, 100, 6, 3, 0xFFF7E6)]),
        "ZA": Arte(forma: .circulo, fondo: 0xF0B89E, costura: 0x1D2420, capas: [
            .e(60, 58, 22, 22, 0xF2C85B),
            .p("M-4 72 H124 V124 H-4 Z", 0xE0B07A),
            .p("M58 72 L60 46 L62 72 Z", 0x1D2420),
            .e(60, 44, 26, 6, 0x1D2420),
            .e(48, 40, 12, 4, 0x1D2420),
            .e(74, 40, 12, 4, 0x1D2420),
            .e(24, 84, 4, 4, 0x6E4B3A),
            .e(42, 92, 3.5, 3.5, 0x6E4B3A),
            .e(66, 86, 4, 4, 0x6E4B3A),
            .e(88, 94, 3.5, 3.5, 0x6E4B3A),
            .e(102, 82, 3, 3, 0x6E4B3A),
            .e(34, 104, 3, 3, 0x6E4B3A),
            .e(78, 106, 3, 3, 0x6E4B3A)]),
        "CH": Arte(forma: .trazo("M60 4 L110 17 V58 C110 88 88 106 60 116 C32 106 10 88 10 58 V17 Z"), fondo: 0xB4CEDA, costura: 0x1D2420, capas: [
            .p("M-4 92 L30 44 L50 70 L70 34 L124 92 Z", 0x5D7D8A),
            .p("M30 44 L38 56 L33 54 L26 52 Z", 0xFFFDF8),
            .p("M70 34 L80 48 L74 46 L68 52 L62 46 Z", 0xFFFDF8),
            .p("M-4 84 Q30 76 60 84 T124 82 V124 H-4 Z", 0x47866D),
            .p("M84 16 h14 v14 h-14 z", 0xC8553D),
            .p("M89 18 h4 v10 h-4 z M86 21 h10 v4 h-10 z", 0xFFFDF8)]),
        "CO": Arte(forma: .trazo("M60 4 L109 32 V88 L60 116 L11 88 V32 Z"), fondo: 0xCDEB9B, costura: 0x1D2420, capas: [
            .p("M-4 70 Q30 40 60 62 T124 56 V124 H-4 Z", 0x6E8C72),
            .p("M-4 84 Q40 64 80 80 T124 74 V124 H-4 Z", 0x47866D),
            .p("M38 92 L40 30 L42 92 Z", 0x6E4B3A),
            .p("M76 92 L78 22 L80 92 Z", 0x6E4B3A),
            .e(40, 30, 10, 4, 0x244C3D),
            .e(40, 27, 6, 6, 0x244C3D),
            .e(78, 22, 10, 4, 0x244C3D),
            .e(78, 19, 6, 6, 0x244C3D),
            .p("M-4 96 Q30 90 60 96 T124 94 V124 H-4 Z", 0x244C3D)]),
        "IS": Arte(forma: .circulo, fondo: 0x1D2B33, costura: 0xCDEB9B, capas: [
            .p("M-4 40 Q30 18 60 34 T124 26 V46 Q90 36 60 52 T-4 58 Z", 0x8FD4A8, 0.85),
            .p("M-4 54 Q40 40 70 56 T124 48 V58 Q90 54 64 64 T-4 68 Z", 0xCDEB9B, 0.55),
            .e(28, 18, 1.4, 1.4, 0xFFF7E6),
            .e(92, 14, 1.2, 1.2, 0xFFF7E6),
            .e(70, 22, 1, 1, 0xFFF7E6),
            .p("M-4 96 L34 62 L52 80 L76 56 L124 96 Z", 0x3F5C68),
            .p("M76 56 L84 64 L78 63 L72 66 L68 62 Z", 0xFFFDF8),
            .p("M-4 92 H124 V124 H-4 Z", 0x252D29)]),
        "GB-SCT": Arte(forma: .trazo("M26 4 H94 Q116 4 116 26 V94 Q116 116 94 116 H26 Q4 116 4 94 V26 Q4 4 26 4 Z"), fondo: 0xB4CEDA, costura: 0x1D2420, capas: [
            .e(36, 28, 18, 6, 0xFFFDF8, 0.9),
            .e(84, 20, 14, 5, 0xFFFDF8, 0.9),
            .p("M-4 74 Q24 40 52 64 Q74 44 124 70 V124 H-4 Z", 0x9A7BA0),
            .p("M-4 86 Q40 70 80 84 T124 80 V124 H-4 Z", 0x6E8C72),
            .p("M-4 98 Q40 92 124 98 V124 H-4 Z", 0x5D7D8A),
            .p("M20 82 h10 v-14 l-5 -6 l-5 6 z", 0x1D2420)]),
    ]
}
