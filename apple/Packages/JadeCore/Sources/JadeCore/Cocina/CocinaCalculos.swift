import Foundation

/// Escalado de cantidades según los comensales.
public enum Escalado {
    /// Cantidad para `comensales` a partir de la que lleva la receta para `base`.
    public static func cantidad(_ q: Double, base: Int, comensales: Int) -> Double {
        guard base > 0 else { return q }
        return q * Double(comensales) / Double(base)
    }

    /// «1,5», «2», «0,25»: hasta dos decimales, sin ceros de más y con coma (es_ES).
    public static func texto(_ q: Double) -> String {
        let r = (q * 100).rounded() / 100
        if r == r.rounded() { return String(Int(r)) }
        return r.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es_ES")))
    }

    public static func etiqueta(_ i: RecipeIngredient, base: Int, comensales: Int) -> String {
        guard let q = i.quantity else { return "" }
        let n = texto(cantidad(q, base: base, comensales: comensales))
        return (i.unit?.isEmpty == false) ? "\(n) \(i.unit!)" : n
    }
}

/// Qué hay en la despensa de cada ingrediente. Cauteloso: si no puede comparar, lo dice en vez de suponer.
public enum Disponibilidad: Sendable, Equatable {
    /// Hay suficiente (o hay y no se puede comparar la unidad).
    case hay
    /// Hay, pero menos de lo que pide la receta, o el producto está «poco».
    case poco
    /// No hay (o está agotado).
    case falta
    /// El ingrediente no está enlazado a un producto: no se puede saber.
    case sinEnlace

    public var cuentaComoFalta: Bool { self == .falta || self == .poco }

    public static func de(_ i: RecipeIngredient, necesita: Double?, despensa: [PantryItem]) -> Disponibilidad {
        guard let producto = i.productId else { return .sinEnlace }
        let propios = despensa.filter { $0.deletedAt == nil && $0.productId == producto }
        if propios.isEmpty { return .falta }
        // Seguimiento exacto: se suma lo que haya en la misma unidad.
        let exactos = propios.filter { $0.quantity != nil }
        if !exactos.isEmpty {
            let mismaUnidad = exactos.filter { normalizar($0.unit) == normalizar(i.unit) }
            if mismaUnidad.isEmpty { return exactos.contains { ($0.quantity ?? 0) > 0 } ? .hay : .falta }
            let total = mismaUnidad.compactMap(\.quantity).reduce(0, +)
            if total <= 0 { return .falta }
            if let n = necesita, total < n { return .poco }
            return .hay
        }
        // Seguimiento simple: «Hay», «Poco» o «Agotado».
        if propios.contains(where: { $0.level == .available }) { return .hay }
        if propios.contains(where: { $0.level == .low }) { return .poco }
        return .falta
    }

    /// Lo que hay en casa en la unidad de la receta (seguimiento exacto). `nil` si no se puede comparar.
    public static func enCasa(_ i: RecipeIngredient, despensa: [PantryItem]) -> Double? {
        guard let producto = i.productId else { return nil }
        let exactos = despensa.filter { $0.deletedAt == nil && $0.productId == producto && $0.quantity != nil && normalizar($0.unit) == normalizar(i.unit) }
        return exactos.isEmpty ? nil : exactos.compactMap(\.quantity).reduce(0, +)
    }

    private static func normalizar(_ u: String?) -> String { (u ?? "").trimmingCharacters(in: .whitespaces).lowercased() }
}
