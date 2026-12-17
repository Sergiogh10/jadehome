import JadeCore
import JadeUI
import SwiftData
import SwiftUI

private enum PestanaSuscripciones: CaseIterable {
    case activas, prueba, pausa, canceladas
    var estado: SubscriptionStatus {
        switch self { case .activas: .active; case .prueba: .trial; case .pausa: .paused; case .canceladas: .cancelled }
    }
    var titulo: String {
        switch self {
        case .activas: String(localized: "Activas")
        case .prueba: String(localized: "Prueba")
        case .pausa: String(localized: "Pausa")
        case .canceladas: String(localized: "Canceladas")
        }
    }
}

/// Colores de las fichas y de la barra de reparto, siempre de los tokens.
private let tonos: [Color] = [JadeColor.sun, JadeColor.lime, JadeColor.rose, JadeColor.petrol, JadeColor.sand, JadeColor.sage, JadeColor.terracotta]

/// Suscripciones de un ámbito (lienzo `SubsMobile`): gasto al mes y su reparto, próxima renovación, pestañas por estado y una tarjeta por suscripción.
struct SuscripcionesView: View {
    @Environment(AppModel.self) private var model
    var ambito: ScopeKind = .personal
    @Query(filter: #Predicate<Subscription> { $0.deletedAt == nil }, sort: \Subscription.nextRenewal) private var todas: [Subscription]
    @Query(filter: #Predicate<SubscriptionPrice> { $0.deletedAt == nil }) private var precios: [SubscriptionPrice]
    @State private var pestana: PestanaSuscripciones = .activas
    @State private var creando = false
    @State private var detalle: Subscription?
    @State private var avisando: Subscription?

    private var subs: [Subscription] { todas.filter { $0.scopeRaw == ambito.rawValue } }
    private func historial(_ s: Subscription) -> [SubscriptionPrice] { precios.filter { $0.subscriptionId == s.id } }
    private func color(_ s: Subscription) -> Color {
        let orden = Suscripciones.reparto(subs).map(\.suscripcion.id)
        return tonos[(orden.firstIndex(of: s.id) ?? abs(s.id.uuidString.utf8.reduce(0) { $0 + Int($1) })) % tonos.count]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Suscripciones", ambito: ambito == .family ? .family : .personal)
                if subs.isEmpty {
                    EmptyState(symbol: "arrow.triangle.2.circlepath", title: "Sin suscripciones", message: "Apunta lo que se renueva solo y te avisamos antes del cobro.", actionTitle: "Añadir suscripción") { creando = true }
                } else {
                    panel
                    if let p = Suscripciones.proximas(subs, limite: 1).first { proxima(p) }
                    pestanas
                    let visibles = subs.filter { $0.status == pestana.estado }
                    if visibles.isEmpty {
                        Text("Nada en este apartado.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                    } else {
                        ForEach(visibles) { tarjeta($0) }
                    }
                    JadeButton("Añadir suscripción") { creando = true }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $creando) { SuscripcionSheet(ambito: ambito) }
        .sheet(item: $detalle) { s in SuscripcionDetalle(suscripcion: s, historial: historial(s)) }
        .confirmationDialog("¿Cuándo te avisamos?", isPresented: Binding(get: { avisando != nil }, set: { if !$0 { avisando = nil } }), titleVisibility: .visible) {
            Button("El mismo día") { avisar(0) }
            Button("1 día antes") { avisar(1) }
            Button("3 días antes") { avisar(3) }
            Button("1 semana antes") { avisar(7) }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("La notificación no muestra nombres ni importes.") }
    }

    private func avisar(_ dias: Int) {
        guard let s = avisando else { return }
        s.remindDaysBefore = dias
        try? model.repoSuscripciones()?.guardar(s)
        model.actualizarPendientes(); model.pedirSync()
        Task { await model.pedirPermisoAvisos() }
        avisando = nil
    }

    private var panel: some View {
        let reparto = Suscripciones.reparto(subs)
        return VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("AL MES").font(.jade(.label)).foregroundStyle(JadeColor.lime)
                    Text(verbatim: model.dinero(Suscripciones.totalMensual(subs))).font(.custom(JadeFontFamily.bricolage, size: 44, relativeTo: .largeTitle).weight(.heavy)).monospacedDigit().foregroundStyle(JadeColor.lime).lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(verbatim: model.dinero(Suscripciones.totalAnual(subs))).font(.jade(.title3)).monospacedDigit().foregroundStyle(JadeColor.cream)
                    Text("al año").font(.jade(.footnote)).foregroundStyle(JadeColor.cream.opacity(0.75))
                }
            }
            if !reparto.isEmpty {
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        ForEach(reparto, id: \.suscripcion.id) { parte in color(parte.suscripcion).frame(width: geo.size.width * parte.fraccion) }
                    }
                }
                .frame(height: 24).clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(JadeColor.cream, lineWidth: JadeMetrics.borderWidth) }
                .accessibilityLabel("Reparto del gasto mensual")
                if let primera = reparto.first {
                    Text("\(primera.suscripcion.name) es el \(Int((primera.fraccion * 100).rounded())) % del total.").font(.jade(.footnote)).foregroundStyle(JadeColor.cream.opacity(0.85))
                }
            }
        }
        .padding(JadeSpacing.lg).frame(maxWidth: .infinity, alignment: .leading)
        .background(JadeColor.dataPanel, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
    }

    private func cuando(_ fecha: String) -> String {
        switch Suscripciones.dias(hasta: fecha, desde: .now) {
        case 0: String(localized: "SE RENUEVA HOY")
        case 1: String(localized: "MAÑANA SE RENUEVA")
        case let d? where d > 1: String(localized: "EN \(d) DÍAS SE RENUEVA")
        default: String(localized: "PENDIENTE DE ANOTAR")
        }
    }

    private func proxima(_ s: Subscription) -> some View {
        let fecha = s.status == .trial ? (s.trialEndsOn ?? s.nextRenewal) : s.nextRenewal
        return Button { detalle = s } label: {
            JadeCard(fill: JadeColor.sun) {
                HStack(spacing: JadeSpacing.sm) {
                    Text(verbatim: diaCorto(fecha)).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.ink)
                        .padding(JadeSpacing.xs).background(JadeColor.surface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(JadeColor.ink, lineWidth: JadeMetrics.borderWidth) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: cuando(fecha)).font(.jade(.label)).foregroundStyle(JadeColor.ink)
                        Text(verbatim: "\(s.name) · \(model.dinero(s.amount))").font(.jade(.title3)).foregroundStyle(JadeColor.ink)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var pestanas: some View {
        HStack(spacing: 4) {
            ForEach(PestanaSuscripciones.allCases, id: \.self) { p in
                let n = subs.filter { $0.status == p.estado }.count
                Button { pestana = p } label: {
                    Text(verbatim: n > 0 ? "\(p.titulo) \(n)" : p.titulo).font(.jade(.footnote)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(pestana == p ? JadeColor.lime : JadeColor.text)
                        .frame(maxWidth: .infinity, minHeight: JadeMetrics.minTapTarget)
                        .background(pestana == p ? JadeColor.dataPanel : Color.clear, in: RoundedRectangle(cornerRadius: 13))
                }
                .accessibilityAddTraits(pestana == p ? .isSelected : [])
            }
        }
        .padding(4)
        .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
    }

    private func meta(_ s: Subscription) -> String {
        let base: String
        switch s.status {
        case .active: base = String(localized: "Renueva el \(diaCorto(s.nextRenewal))")
        case .trial: base = String(localized: "Prueba hasta el \(diaCorto(s.trialEndsOn ?? s.nextRenewal))")
        case .paused: base = String(localized: "En pausa")
        case .cancelled: base = String(localized: "Cancelada")
        }
        return [base, s.paymentMethodLabel].compactMap { $0 }.joined(separator: " · ")
    }

    private func tarjeta(_ s: Subscription) -> some View {
        let cambio = Suscripciones.ultimoCambio(historial(s))
        return JadeCard {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                HStack(spacing: JadeSpacing.sm) {
                    Text(verbatim: String(s.name.prefix(1)).uppercased()).font(.jade(.title3)).foregroundStyle(JadeColor.ink)
                        .frame(width: 48, height: 48).background(color(s), in: RoundedRectangle(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(JadeColor.ink, lineWidth: JadeMetrics.borderWidth) }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: s.name).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).lineLimit(1)
                        Text(verbatim: meta(s)).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(verbatim: model.dinero(s.amount)).font(.jade(.title3)).monospacedDigit().foregroundStyle(JadeColor.text)
                        Text(verbatim: s.cycle.texto.lowercased()).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                    }
                }
                if let c = cambio, c.ahora > c.antes { nota(String(localized: "Subió de \(model.dinero(c.antes)) a \(model.dinero(c.ahora))"), JadeColor.terracotta) }
                if s.status == .trial { nota(String(localized: "Te avisaremos antes de que empiece a cobrar"), JadeColor.sun) }
                HStack(spacing: JadeSpacing.xs) {
                    JadeButton("Gestionar", variant: .secondary) { detalle = s }
                    if s.status == .active || s.status == .trial { JadeButton("Avisos", variant: .secondary) { avisando = s } }
                }
            }
        }
        .opacity(s.status == .cancelled ? 0.7 : 1)
    }

    private func nota(_ texto: String, _ color: Color) -> some View {
        Text(verbatim: texto).font(.jade(.footnote)).foregroundStyle(JadeColor.ink)
            .padding(JadeSpacing.xs).frame(maxWidth: .infinity, alignment: .leading).background(color, in: RoundedRectangle(cornerRadius: 12))
    }
}
