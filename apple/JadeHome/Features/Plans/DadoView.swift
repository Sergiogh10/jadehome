import JadeCore
import JadeUI
import SwiftData
import SwiftUI

private enum Gasto: CaseIterable {
    case gratis, barato, igual
    var titulo: LocalizedStringKey { switch self { case .gratis: "Gratis"; case .barato: "Hasta 30 €"; case .igual: "Da igual" } }
    var maximo: Money? { switch self { case .gratis: Money.zero; case .barato: Money(cents: 3000); case .igual: nil } }
}
private enum Rato: CaseIterable {
    case corto, medio, dia
    var titulo: LocalizedStringKey { switch self { case .corto: "Un rato"; case .medio: "Medio día"; case .dia: "Día entero" } }
    var maximo: Int? { switch self { case .corto: 180; case .medio: 360; case .dia: nil } }
}

/// «¿Qué hacemos hoy?» (lienzo `PlansMobile`): el dado elige entre los planes pendientes que encajan.
struct DadoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var sinMovimiento
    @Query(filter: #Predicate<Plan> { $0.deletedAt == nil }) private var planes: [Plan]
    @Query(filter: #Predicate<PlanFavorite> { $0.deletedAt == nil }) private var favoritos: [PlanFavorite]
    @State private var gasto: Gasto = .igual
    @State private var rato: Rato = .dia
    @State private var soloComunes = false
    @State private var elegido: UUID?
    @State private var tiradas = 0

    private var candidatos: [Plan] {
        var f = FiltroPlanes()
        f.presupuestoMaximo = gasto.maximo; f.minutosMaximos = rato.maximo; f.soloCoincidencias = soloComunes
        return Planes.candidatos(planes, favoritos: favoritos, filtro: f)
    }
    private var actual: Plan? { candidatos.first { $0.id == elegido } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                HStack {
                    Text("¿Qué hacemos hoy?").font(.jade(.title1)).foregroundStyle(JadeColor.ink)
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 18, weight: .heavy)).foregroundStyle(JadeColor.ink).frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget) }
                        .accessibilityLabel("Cerrar")
                }
                Text("Presupuesto").font(.jade(.label)).foregroundStyle(JadeColor.ink)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(Gasto.allCases, id: \.self) { g in Chip(g.titulo, activo: gasto == g) { gasto = g } } }
                Text("Tiempo").font(.jade(.label)).foregroundStyle(JadeColor.ink)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(Rato.allCases, id: \.self) { r in Chip(r.titulo, activo: rato == r) { rato = r } } }
                Toggle("Solo lo que os apetece a los dos", isOn: $soloComunes).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.ink)
                tarjeta
                Text(candidatos.count == 1 ? String(localized: "1 plan encaja") : String(localized: "\(candidatos.count) planes encajan")).font(.jade(.footnote)).foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity)
                JadeButton("Tirar el dado") { tirar() }.disabled(candidatos.isEmpty)
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.rose.ignoresSafeArea())
        .sensoryFeedback(.impact, trigger: tiradas)
    }

    private var tarjeta: some View {
        VStack(spacing: JadeSpacing.sm) {
            Image(systemName: actual?.category.simbolo ?? "dice.fill").font(.system(size: 64, weight: .bold)).foregroundStyle(JadeColor.ink)
                .rotationEffect(.degrees(sinMovimiento ? 0 : Double(tiradas) * 360))
            if let p = actual {
                Text(verbatim: p.title).font(.jade(.title1)).multilineTextAlignment(.center)
                if let d = p.details { Text(verbatim: d).font(.jade(.callout)).multilineTextAlignment(.center) }
                Text(verbatim: [p.category.texto, p.budget.map { model.dinero($0) }, p.locationName].compactMap { $0 }.joined(separator: " · ")).font(.jade(.footnote))
            } else {
                Text(candidatos.isEmpty ? "Nada encaja. Probad con otro presupuesto o más tiempo." : "Tirad el dado.").font(.jade(.title3)).multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(JadeColor.ink).padding(JadeSpacing.lg).frame(maxWidth: .infinity, minHeight: 260)
        .background(JadeColor.sand, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        .accessibilityElement(children: .combine)
    }

    private func tirar() {
        // Nunca sale dos veces seguidas el mismo si hay otro.
        let opciones = candidatos.count > 1 ? candidatos.filter { $0.id != elegido } : candidatos
        withAnimation(sinMovimiento ? nil : .spring(response: 0.6, dampingFraction: 0.6)) {
            tiradas += 1
            elegido = opciones.randomElement()?.id
        }
    }
}
