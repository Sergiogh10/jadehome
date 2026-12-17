import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Presupuestos, objetivos de ahorro y acceso a recurrentes dentro de «Mis finanzas» (lienzo `FinMobile`).
struct PlanSecciones: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<FinBudget> { $0.deletedAt == nil }, sort: \FinBudget.createdAt) private var presupuestos: [FinBudget]
    @Query(filter: #Predicate<FinGoal> { $0.deletedAt == nil }, sort: \FinGoal.createdAt) private var objetivos: [FinGoal]
    @Query(filter: #Predicate<FinGoalContribution> { $0.deletedAt == nil }) private var aportaciones: [FinGoalContribution]
    @Query(filter: #Predicate<FinRecurringRule> { $0.deletedAt == nil }) private var reglas: [FinRecurringRule]
    let ambito: ScopeKind
    let categorias: [FinCategory]
    let movimientos: [FinTransaction]
    @State private var editandoPresupuesto: FinBudget?
    @State private var nuevoPresupuesto = false
    @State private var nuevoObjetivo = false
    @State private var aportando: FinGoal?
    @State private var celebrando: FinGoal?

    private var visibles: [FinGoal] { objetivos.filter { $0.status != .archived && $0.scopeRaw == ambito.rawValue } }
    private var propios: [FinBudget] { presupuestos.filter { $0.scopeRaw == ambito.rawValue } }
    private var repetidos: Int { reglas.filter { $0.scopeRaw == ambito.rawValue }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            seccionPresupuestos
            seccionObjetivos
            if ambito == .personal { NavigationLink { SuscripcionesView() } label: {
                JadeCard {
                    HStack {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.jade(.title3)).foregroundStyle(JadeColor.text)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Suscripciones").font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                            Text("Renovaciones, pruebas y precios").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(JadeColor.textSecondary)
                    }
                }
            }
            .buttonStyle(.plain) }
            NavigationLink { RecurrentesView(ambito: ambito) } label: {
                JadeCard {
                    HStack {
                        Image(systemName: "repeat").font(.jade(.title3)).foregroundStyle(JadeColor.text)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Recurrentes").font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                            Text(repetidos == 0 ? "Nómina, alquiler, cuotas…" : "\(repetidos) configurados").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(JadeColor.textSecondary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $nuevoPresupuesto) { PresupuestoSheet(categorias: categorias) }
        .sheet(item: $editandoPresupuesto) { p in PresupuestoSheet(categorias: categorias, presupuesto: p) }
        .sheet(isPresented: $nuevoObjetivo) { ObjetivoSheet(ambito: ambito) }
        .sheet(item: $aportando) { g in
            AportarSheet(objetivo: g, progreso: Objetivos.progreso(g, aportaciones: aportaciones)) { celebrando = g }
        }
        .fullScreenCover(item: $celebrando) { g in Celebracion(objetivo: g) }
    }

    private var seccionPresupuestos: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack {
                Text("Presupuestos").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                Spacer()
                Button { nuevoPresupuesto = true } label: { Image(systemName: "plus").font(.jade(.title3)).foregroundStyle(JadeColor.text).frame(minWidth: JadeMetrics.minTapTarget, minHeight: JadeMetrics.minTapTarget) }
                    .accessibilityLabel("Añadir presupuesto")
            }
            if propios.isEmpty {
                JadeCard { Text("Pon un tope mensual a una categoría y verás cuánto te queda.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading) }
            } else {
                JadeCard {
                    VStack(spacing: JadeSpacing.sm) {
                        ForEach(propios) { p in
                            Button { editandoPresupuesto = p } label: { filaPresupuesto(p) }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func filaPresupuesto(_ p: FinBudget) -> some View {
        let e = Presupuestos.estado(p, movimientos: movimientos, categorias: categorias, en: .now)
        let cat = categorias.first { $0.id == p.categoryId }
        let color = e.excedido ? JadeColor.terracotta : (e.fraccion > 0.8 ? JadeColor.sun : Color(hexString: cat?.color ?? "#CDEB9B"))
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: cat?.name ?? String(localized: "Categoría borrada")).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                if p.period == .yearly { Text("anual").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary) }
                Spacer()
                Text(verbatim: "\(model.dinero(e.gastado)) / \(model.dinero(e.presupuesto))").font(.jade(.callout)).monospacedDigit().foregroundStyle(JadeColor.text)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(JadeColor.bg)
                    Capsule().fill(color).frame(width: max(8, geo.size.width * e.fraccion))
                }
                .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: 1.5) }
            }
            .frame(height: 12)
            Text(e.excedido ? "Te has pasado \(model.dinero(e.gastado - e.presupuesto))" : "Quedan \(model.dinero(e.restante))")
                .font(.jade(.footnote)).foregroundStyle(e.excedido ? JadeColor.danger : JadeColor.textSecondary)
        }
        .frame(minHeight: JadeMetrics.minTapTarget)
        .accessibilityElement(children: .combine)
    }

    private var seccionObjetivos: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack {
                Text("Objetivos de ahorro").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                Spacer()
                Button { nuevoObjetivo = true } label: { Image(systemName: "plus").font(.jade(.title3)).foregroundStyle(JadeColor.text).frame(minWidth: JadeMetrics.minTapTarget, minHeight: JadeMetrics.minTapTarget) }
                    .accessibilityLabel("Añadir objetivo")
            }
            if visibles.isEmpty {
                JadeCard { Text("Un viaje, un colchón, una bici… Ponle meta y ve aportando.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading) }
            } else {
                ForEach(visibles) { g in
                    let p = Objetivos.progreso(g, aportaciones: aportaciones)
                    JadeCard(fill: Color(hexString: g.color), action: { aportando = g }) {
                        HStack(spacing: JadeSpacing.sm) {
                            ZStack {
                                Circle().stroke(JadeColor.ink.opacity(0.18), lineWidth: 8)
                                Circle().trim(from: 0, to: p.fraccion).stroke(JadeColor.ink, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                                Text(verbatim: "\(Int((p.fraccion * 100).rounded()))%").font(.jade(.footnote)).foregroundStyle(JadeColor.ink).monospacedDigit()
                            }
                            .frame(width: 64, height: 64)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: g.name).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.ink)
                                Text(verbatim: "\(model.dinero(p.ahorrado)) de \(model.dinero(p.meta))").font(.jade(.callout)).monospacedDigit().foregroundStyle(JadeColor.ink)
                                if p.cumplido { Text("¡Conseguido!").font(.jade(.footnote)).foregroundStyle(JadeColor.ink) }
                                else if let f = g.targetDate { Text("Para el \(diaCorto(f))").font(.jade(.footnote)).foregroundStyle(JadeColor.ink.opacity(0.75)) }
                            }
                            Spacer()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

/// Pantalla de celebración al cumplir un objetivo. Sin puntos ni marcadores: solo alegría.
struct Celebracion: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var sinMovimiento
    let objetivo: FinGoal
    @State private var animado = false

    var body: some View {
        VStack(spacing: JadeSpacing.lg) {
            Spacer()
            Image(systemName: "party.popper.fill").font(.system(size: 88)).foregroundStyle(JadeColor.ink)
                .scaleEffect(animado || sinMovimiento ? 1 : 0.4).rotationEffect(.degrees(animado || sinMovimiento ? 0 : -20))
            Text("¡Lo habéis conseguido!").font(.jade(.display)).multilineTextAlignment(.center).foregroundStyle(JadeColor.ink)
            Text(verbatim: objetivo.name).font(.jade(.title2)).foregroundStyle(JadeColor.ink)
            Spacer()
            JadeButton("Genial") { dismiss() }
        }
        .padding(JadeSpacing.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hexString: objetivo.color).ignoresSafeArea())
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.55)) { animado = true } }
        .accessibilityElement(children: .combine)
    }
}
