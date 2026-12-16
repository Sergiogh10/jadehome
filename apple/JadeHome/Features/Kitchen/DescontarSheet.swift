import JadeCore
import JadeUI
import SwiftUI

/// Antes de descontar de la despensa: la app propone, la persona corrige y solo entonces se aplica (`cook_meal`).
struct DescontarSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let entrada: MealPlanEntry
    let titulo: String
    @State var lineas: [LineaConsumo]
    var alTerminar: () -> Void = {}
    @State private var enviando = false
    @State private var error: AppError?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("¡A la mesa!").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                Text(verbatim: titulo).font(.jade(.title3)).foregroundStyle(JadeColor.textSecondary)
                if lineas.isEmpty {
                    Text("No hay nada de esta receta en la despensa que se pueda descontar. Marca la comida como cocinada y listo.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                } else {
                    Text("Esto es lo que descontaremos de la despensa. Corrige lo que haga falta.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                }
                ForEach($lineas) { $l in fila($l) }
                if let error { ErrorBanner(error) }
                JadeButton(enviando ? "Guardando…" : "Marcar como cocinada") { Task { await confirmar() } }.disabled(enviando)
                JadeButton("Ahora no", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
    }

    @ViewBuilder private func fila(_ l: Binding<LineaConsumo>) -> some View {
        let v = l.wrappedValue
        JadeCard {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                HStack {
                    Text(verbatim: v.nombre).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                    Spacer()
                    if let casa = v.enCasa { Text("Hay \(Escalado.texto(casa)) \(v.unidad ?? "")").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary) }
                }
                if v.esExacto {
                    HStack {
                        paso("−", "Menos \(v.nombre)") { l.wrappedValue.cantidad = max(0, (l.wrappedValue.cantidad ?? 0) - salto(v)) }
                        Text(verbatim: "\(Escalado.texto(v.cantidad ?? 0)) \(v.unidad ?? "")").font(.jade(.title3)).monospacedDigit().frame(maxWidth: .infinity).foregroundStyle(JadeColor.text)
                        paso("+", "Más \(v.nombre)") { l.wrappedValue.cantidad = min(v.enCasa ?? 0, (l.wrappedValue.cantidad ?? 0) + salto(v)) }
                    }
                } else {
                    HStack(spacing: JadeSpacing.xs) {
                        Chip("No tocar", activo: v.nivel == nil) { l.wrappedValue.nivel = nil }
                        Chip("Queda poco", activo: v.nivel == .low) { l.wrappedValue.nivel = .low }
                        Chip("Agotado", activo: v.nivel == .out) { l.wrappedValue.nivel = .out }
                    }
                }
            }
        }
    }

    /// Salto del botón: 1 para unidades, 50 para gramos y mililitros, 0,25 si la cantidad es pequeña.
    private func salto(_ l: LineaConsumo) -> Double {
        let u = (l.unidad ?? "").lowercased()
        if u == "g" || u == "ml" { return (l.enCasa ?? 0) >= 500 ? 50 : 10 }
        return (l.enCasa ?? 0) <= 2 ? 0.25 : 1
    }

    private func paso(_ s: String, _ etiqueta: String, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Text(verbatim: s).font(.jade(.title2)).foregroundStyle(JadeColor.ink).frame(width: 56, height: 56)
                .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
                .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
        .accessibilityLabel(Text(verbatim: etiqueta))
    }

    private func confirmar() async {
        enviando = true; error = nil
        defer { enviando = false }
        do {
            // Solo viajan las líneas con algo que cambiar.
            let utiles = lineas.filter { $0.esExacto ? ($0.cantidad ?? 0) > 0 : $0.nivel != nil }
            try await model.cocinar(entrada, lineas: utiles)
            alTerminar()
            dismiss()
        } catch { self.error = AppError.from(error) }
    }
}

/// Mensaje de error en línea (mismo aspecto en las hojas de cocina).
struct ErrorBanner: View {
    let error: AppError
    init(_ error: AppError) { self.error = error }
    var body: some View {
        Text(error.message).font(.jade(.callout)).foregroundStyle(JadeColor.danger)
            .padding(JadeSpacing.xs).frame(maxWidth: .infinity, alignment: .leading)
            .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusCard))
            .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusCard).strokeBorder(JadeColor.danger, lineWidth: JadeMetrics.borderWidth) }
    }
}
