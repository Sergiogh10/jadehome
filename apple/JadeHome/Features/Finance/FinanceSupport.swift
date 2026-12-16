import JadeCore
import JadeUI
import SwiftUI

extension AppModel {
    @MainActor func repoFinanzas() -> FinanzasRepository? {
        guard let id = yoId else { return nil }
        return FinanzasRepository(context: container.mainContext, currentUserId: id)
    }
    /// Importe listo para enseñar, respetando «Ocultar importes».
    func dinero(_ m: Money) -> String { m.formatted(hidden: ajustes.hideAmounts) }
}

extension AccountType {
    var titulo: LocalizedStringKey {
        switch self {
        case .checking: "Corriente"; case .cash: "Efectivo"; case .savings: "Ahorro"; case .investment: "Inversión"; case .fund: "Fondo"
        case .deposit: "Depósito"; case .loan: "Préstamo"; case .debt: "Deuda"; case .other_asset: "Otro activo"
        }
    }
    var etiqueta: String {
        switch self {
        case .checking: "CORRIENTE"; case .cash: "EFECTIVO"; case .savings: "AHORRO"; case .investment: "INVERSIÓN"; case .fund: "FONDO"
        case .deposit: "DEPÓSITO"; case .loan: "PRÉSTAMO"; case .debt: "DEUDA"; case .other_asset: "ACTIVO"
        }
    }
    /// Color de la tarjeta de la cuenta (lienzo `FinMobile`).
    var fondo: Color {
        switch self {
        case .checking: JadeColor.jadeDeep; case .savings: JadeColor.lime; case .investment, .fund: JadeColor.petrol
        case .cash: JadeColor.surface; case .loan, .debt: JadeColor.rose; case .deposit: JadeColor.sand; case .other_asset: JadeColor.sand
        }
    }
    var textoSobreFondo: Color { self == .checking ? JadeColor.cream : JadeColor.ink }
}

extension TransactionType {
    var titulo: LocalizedStringKey {
        switch self {
        case .income: "Ingreso"; case .expense: "Gasto"; case .transfer: "Transferencia"; case .adjustment: "Ajuste"; case .family_contribution: "Aportación"
        }
    }
}

/// «16 dic» para la fecha `yyyy-MM-dd` de un movimiento.
func diaCorto(_ s: String) -> String {
    guard let d = DiaCalendario.fecha(s) else { return s }
    return d.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "es_ES")))
}

/// Fila de un movimiento: icono de su categoría, descripción, cuenta y fecha, e importe con signo.
struct FilaMovimiento: View {
    @Environment(AppModel.self) private var model
    let movimiento: FinTransaction
    let cuentas: [FinAccount]
    let categorias: [FinCategory]
    /// Cuenta desde la que se mira (para dar el signo de una transferencia).
    var desde: FinAccount?

    private var categoria: FinCategory? { categorias.first { $0.id == movimiento.categoryId } }
    private var cuenta: FinAccount? { cuentas.first { $0.id == movimiento.accountId } }
    private var destino: FinAccount? { cuentas.first { $0.id == movimiento.transferAccountId } }

    private var signo: Int64 {
        if let desde { return Finanzas.efecto(movimiento, en: desde.id) }
        switch movimiento.type {
        case .income: return 1
        case .expense, .family_contribution: return -1
        case .adjustment: return movimiento.adjustmentSign == "minus" ? -1 : 1
        case .transfer: return 0
        }
    }
    private var titulo: String {
        if let d = movimiento.details { return d }
        switch movimiento.type {
        case .transfer: return String(localized: "Transferencia")
        case .adjustment: return String(localized: "Ajuste de saldo")
        default: return categoria?.name ?? String(localized: "Sin descripción")
        }
    }
    private var detalle: String {
        switch movimiento.type {
        case .transfer: return "\(cuenta?.name ?? "—") → \(destino?.name ?? "—") · \(diaCorto(movimiento.date))"
        default: return [categoria?.name, desde == nil ? cuenta?.name : nil, diaCorto(movimiento.date)].compactMap { $0 }.joined(separator: " · ")
        }
    }
    private var importe: String {
        let m = Money(cents: movimiento.amountCents)
        if model.ajustes.hideAmounts { return m.formatted(hidden: true) }
        let s = signo
        return s == 0 ? m.formatted() : (s > 0 ? "+" : "−") + m.formatted()
    }

    var body: some View {
        HStack(spacing: JadeSpacing.sm) {
            Image(systemName: movimiento.type == .transfer ? "arrow.left.arrow.right" : (categoria?.icon ?? (movimiento.type == .income ? "arrow.down.left" : "arrow.up.right")))
                .font(.system(size: 16, weight: .bold)).foregroundStyle(JadeColor.ink)
                .frame(width: 40, height: 40).background(Color(hexString: categoria?.color ?? "#E8DCC4"), in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: titulo).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).lineLimit(1)
                Text(verbatim: detalle).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(verbatim: importe).font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(movimiento.isPending ? JadeColor.textSecondary : JadeColor.text)
        }
        .frame(minHeight: JadeMetrics.minTapTarget + 8)
        .accessibilityElement(children: .combine)
    }
}
