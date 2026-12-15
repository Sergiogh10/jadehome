import SwiftUI

/// Cifra grande con decimales pequeños. Con «ocultar importes» muestra `•••• €` al mismo tamaño.
public struct FigureView: View {
    private let amount: Decimal
    private let currencySymbol: String
    private let hidden: Bool
    private let style: JadeFontStyle

    public init(_ amount: Decimal, currencySymbol: String = "€", hidden: Bool = false, style: JadeFontStyle = .figureL) {
        self.amount = amount
        self.currencySymbol = currencySymbol
        self.hidden = hidden
        self.style = style
    }

    public var body: some View {
        Group {
            if hidden {
                Text(verbatim: "•••• \(currencySymbol)").font(.jade(style))
            } else {
                let partes = Self.partes(amount)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: partes.entero).font(.jade(style))
                    Text(verbatim: "," + partes.decimales).font(.jade(.title2).monospacedDigit())
                    Text(verbatim: " \(currencySymbol)").font(.jade(.title2))
                }
            }
        }
        .foregroundStyle(JadeColor.text)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityLabel(hidden ? Text("figure.hidden") : Text(verbatim: Self.textoCompleto(amount, currencySymbol)))
    }

    /// Parte entera con separador de miles de es_ES y dos decimales.
    static func partes(_ amount: Decimal) -> (entero: String, decimales: String) {
        let cuerpo = formatoNumero.string(from: amount as NSDecimalNumber) ?? "0,00"
        let trozos = cuerpo.split(separator: ",", omittingEmptySubsequences: false)
        return (String(trozos.first ?? "0"), trozos.count > 1 ? String(trozos[1]) : "00")
    }

    static func textoCompleto(_ amount: Decimal, _ simbolo: String) -> String {
        "\(formatoNumero.string(from: amount as NSDecimalNumber) ?? "0,00") \(simbolo)"
    }

    private static let formatoNumero: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        f.usesGroupingSeparator = true
        f.groupingSize = 3
        f.minimumGroupingDigits = 2 // es_ES no agrupa los miles de 4 cifras: 1234,50
        return f
    }()
}
