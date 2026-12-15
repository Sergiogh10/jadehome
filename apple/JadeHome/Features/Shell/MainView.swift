import JadeCore
import JadeUI
import SwiftUI

enum Area: String, CaseIterable, Identifiable, Hashable {
    case inicio, personal, familia, hogar, viajes
    var id: String { rawValue }
    var titulo: LocalizedStringKey {
        switch self { case .inicio: "Inicio"; case .personal: "Personal"; case .familia: "Familia"; case .hogar: "Hogar"; case .viajes: "Viajes" }
    }
    var simbolo: String {
        switch self {
        case .inicio: "house.fill"
        case .personal: "lock.fill"
        case .familia: "person.2.fill"
        case .hogar: "wrench.and.screwdriver.fill"
        case .viajes: "airplane"
        }
    }
}

/// Barra flotante propia con cinco destinos y un `NavigationStack` por pestaña.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var area: Area = .inicio

    private var items: [JadeTabItem<Area>] { Area.allCases.map { JadeTabItem(id: $0, symbol: $0.simbolo, label: $0.titulo) } }

    var body: some View {
        ZStack(alignment: .bottom) {
            ForEach(Area.allCases) { a in
                NavigationStack { contenido(a) }
                    .opacity(a == area ? 1 : 0)
                    .allowsHitTesting(a == area)
                    .accessibilityHidden(a != area)
            }
            VStack(spacing: 0) {
                if model.sinConexion { OfflineBanner(pendingChanges: model.pendientes).transition(.move(edge: .top)) }
                Spacer()
                JadeTabBar(items: items, selection: $area).padding(.bottom, JadeSpacing.xxs)
            }
            .allowsHitTesting(true)
        }
        .animation(.easeOut(duration: 0.2), value: model.sinConexion)
    }

    @ViewBuilder private func contenido(_ a: Area) -> some View {
        switch a {
        case .inicio: HomeView()
        case .personal: AreaVaciaView(titulo: "Personal", simbolo: "lock.fill", mensaje: "Aquí vivirán tus cuentas, notas y regalos. Solo tú los verás.", ambito: .personal)
        case .familia: AreaVaciaView(titulo: "Familia", simbolo: "person.2.fill", mensaje: "Aquí vivirán la compra, las tareas y los gastos comunes. Los veréis los dos.", ambito: .family)
        case .hogar: AreaVaciaView(titulo: "Hogar", simbolo: "wrench.and.screwdriver.fill", mensaje: "Aquí vivirán la casa, el mantenimiento y Jade.", ambito: .family)
        case .viajes: AreaVaciaView(titulo: "Viajes", simbolo: "airplane", mensaje: "Aquí vivirán vuestros viajes, los parches y el mapa.", ambito: .family)
        }
    }
}

/// Las áreas existen desde la Fase 1 pero sin módulos: cada uno llega en su fase.
struct AreaVaciaView: View {
    let titulo: LocalizedStringKey
    let simbolo: String
    let mensaje: LocalizedStringKey
    let ambito: JadeScope

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                HStack {
                    Text(titulo).font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                    Spacer()
                    ScopeBadge(ambito)
                }
                EmptyState(symbol: simbolo, title: "Todavía no hay nada aquí", message: mensaje)
            }
            .padding(.horizontal, JadeSpacing.screenMargin)
            .padding(.top, JadeSpacing.xl)
            .padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
    }
}
