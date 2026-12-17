import JadeCore
import JadeUI
import SwiftUI

extension AppModel {
    @MainActor func repoRecetas() -> RecipeRepository? {
        guard let id = yoId else { return nil }
        return RecipeRepository(context: container.mainContext, currentUserId: id)
    }
}

extension AppModel {
    @MainActor func repoMenu() -> MealPlanRepository? {
        guard let id = yoId else { return nil }
        return MealPlanRepository(context: container.mainContext, currentUserId: id)
    }
}

extension Difficulty {
    var titulo: LocalizedStringKey {
        switch self { case .easy: "Fácil"; case .medium: "Media"; case .hard: "Difícil" }
    }
}

/// Lee un número escrito a la española («1,5») o con punto.
func numero(_ s: String) -> Double? {
    let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    return t.isEmpty ? nil : Double(t)
}

func texto(_ n: Double?) -> String { n.map { Escalado.texto($0) } ?? "" }

/// Píldora seleccionable (mismo aspecto que los selectores del resto de módulos).
struct Chip: View {
    let titulo: LocalizedStringKey
    let activo: Bool
    let accion: () -> Void
    init(_ titulo: LocalizedStringKey, activo: Bool, accion: @escaping () -> Void) { self.titulo = titulo; self.activo = activo; self.accion = accion }
    var body: some View {
        Button(action: accion) {
            Text(titulo).font(.jade(.label)).foregroundStyle(activo ? JadeColor.ink : JadeColor.text)
                .padding(.horizontal, JadeSpacing.sm).frame(minHeight: JadeMetrics.minTapTarget)
                .background(activo ? JadeColor.lime : JadeColor.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
        .accessibilityAddTraits(activo ? .isSelected : [])
    }
}

/// Selector de comensales con botones grandes.
struct ComensalesStepper: View {
    @Binding var valor: Int
    var maximo = 20
    var body: some View {
        HStack(spacing: 0) {
            Button { valor = max(1, valor - 1) } label: { Text("−").font(.jade(.title3)).frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget) }
                .accessibilityLabel("Menos comensales")
            Text("\(valor) pers.").font(.jade(.bodyStrong)).frame(minWidth: 74).monospacedDigit()
            Button { valor = min(maximo, valor + 1) } label: { Text("+").font(.jade(.title3)).frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget) }
                .accessibilityLabel("Más comensales")
        }
        .foregroundStyle(JadeColor.text)
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
    }
}
