import JadeCore
import JadeUI
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(saludo).font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                        Text(verbatim: model.perfil?.nombre ?? "").font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                    }
                    Spacer()
                    NavigationLink { SettingsView() } label: {
                        Image(systemName: "gearshape.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(JadeColor.text)
                            .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                            .background(JadeColor.surface, in: Circle())
                            .overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: 2) }
                    }
                    .accessibilityLabel("Ajustes")
                }

                familia
                estadoSync
                actividad

                NavigationLink { TagsTestView() } label: {
                    JadeCard(fill: JadeColor.lime) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Prueba de sincronización").font(.jade(.title3)).foregroundStyle(JadeColor.ink)
                                Text("Crea etiquetas y mira cómo aparecen en el otro iPhone.").font(.jade(.footnote)).foregroundStyle(JadeColor.ink)
                            }
                            Spacer()
                            Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(JadeColor.ink)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, JadeSpacing.screenMargin)
            .padding(.top, JadeSpacing.lg)
            .padding(.bottom, 110)
        }
        .refreshable { await model.sincronizar() }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var saludo: LocalizedStringKey {
        let hora = Regional.calendar.component(.hour, from: .now)
        return hora < 6 ? "Buenas noches" : hora < 13 ? "Buenos días" : hora < 21 ? "Buenas tardes" : "Buenas noches"
    }

    private var familia: some View {
        JadeCard(fill: JadeColor.jadeDeep) {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                Text(verbatim: model.perfil?.familia ?? "").font(.jade(.title2)).foregroundStyle(JadeColor.cream)
                HStack(spacing: -10) {
                    ForEach(model.perfil?.miembros ?? []) { m in AvatarView(name: m.nombre, tint: Color(hexString: m.color), size: 44) }
                }
                if let perfil = model.perfil {
                    Text(verbatim: perfil.miembros.map(\.nombre).formatted(.list(type: .and).locale(Regional.locale)))
                        .font(.jade(.footnote)).foregroundStyle(JadeColor.cream.opacity(0.85))
                }
            }
        }
    }

    @ViewBuilder private var estadoSync: some View {
        if let error = model.ultimoError {
            ErrorState(message: error.message) { model.pedirSync() }
        } else if model.pendientes > 0 {
            HStack(spacing: JadeSpacing.xs) {
                PendingSyncIcon()
                Text("\(model.pendientes) cambios pendientes de enviar").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
            }
        }
    }

    @ViewBuilder private var actividad: some View {
        if !model.actividad.isEmpty {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                Text("Actividad reciente").jadeFont(.label).foregroundStyle(JadeColor.textSecondary)
                JadeCard {
                    VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                        ForEach(model.actividad.prefix(5), id: \.id) { a in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: a.summary).font(.jade(.callout)).foregroundStyle(JadeColor.text)
                                Text(verbatim: Regional.fechaCorta(a.createdAt) + " · " + Regional.hora(a.createdAt)).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                            }
                        }
                    }
                }
            }
        }
    }
}
