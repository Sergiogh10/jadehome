import SwiftUI

/// Lector de los trazos SVG que usan los parches: M L H V Q T C Z, en mayúscula (absoluto) o minúscula (relativo).
/// Los arcos no se admiten: los círculos y las elipses se dibujan como figuras.
enum TrazoSVG {
    static func path(_ d: String) -> Path {
        var p = Path()
        var fichas: [String] = []
        var numero = ""
        func cerrar() { if !numero.isEmpty { fichas.append(numero); numero = "" } }
        for c in d {
            if c.isLetter { cerrar(); fichas.append(String(c)) }
            else if c == "-" { cerrar(); numero = "-" }
            else if c.isNumber || c == "." { numero.append(c) }
            else { cerrar() }
        }
        cerrar()

        var i = 0
        var orden = ""
        var actual = CGPoint.zero
        var control: CGPoint?
        func leer() -> CGFloat { defer { i += 1 }; return i < fichas.count ? CGFloat(Double(fichas[i]) ?? 0) : 0 }
        func punto(_ relativo: Bool) -> CGPoint {
            let x = leer(), y = leer()
            return relativo ? CGPoint(x: actual.x + x, y: actual.y + y) : CGPoint(x: x, y: y)
        }
        while i < fichas.count {
            if let f = fichas[i].first, f.isLetter { orden = fichas[i]; i += 1 }
            let rel = orden == orden.lowercased()
            var nuevoControl: CGPoint?
            switch orden.uppercased() {
            case "M": actual = punto(rel); p.move(to: actual); orden = rel ? "l" : "L"
            case "L": actual = punto(rel); p.addLine(to: actual)
            case "H": let x = leer(); actual.x = rel ? actual.x + x : x; p.addLine(to: actual)
            case "V": let y = leer(); actual.y = rel ? actual.y + y : y; p.addLine(to: actual)
            case "Q":
                let c = punto(rel), fin = punto(rel)
                p.addQuadCurve(to: fin, control: c); actual = fin; nuevoControl = c
            case "T":
                let c = control.map { CGPoint(x: 2 * actual.x - $0.x, y: 2 * actual.y - $0.y) } ?? actual
                let fin = punto(rel)
                p.addQuadCurve(to: fin, control: c); actual = fin; nuevoControl = c
            case "C":
                let c1 = punto(rel), c2 = punto(rel), fin = punto(rel)
                p.addCurve(to: fin, control1: c1, control2: c2); actual = fin
            case "Z": p.closeSubpath(); actual = p.currentPoint ?? actual
            default: i += 1
            }
            control = nuevoControl
        }
        return p
    }
}
