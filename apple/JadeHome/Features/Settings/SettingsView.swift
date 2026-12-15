import JadeCore
import JadeUI
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmandoSalida = false
    @State private var editandoNombre = false
    @State private var nombreNuevo = ""

    var body: some View {
        @Bindable var ajustes = model.ajustes
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Ajustes").font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                perfil

                grupo("Apariencia") {
                    Picker("Tema", selection: $ajustes.appearance) {
                        ForEach(Apariencia.allCases) { Text($0.titulo).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.vertical, JadeSpacing.xs)
                }

                grupo("Privacidad y seguridad") {
                    interruptor("Abrir con Face ID", icono: "faceid", color: JadeColor.lime, valor: $ajustes.faceIDEnabled)
                    interruptor("Ocultar importes", icono: "eye.slash", color: JadeColor.rose, valor: $ajustes.hideAmounts, detalle: "Útil si enseñas el móvil")
                    NavigationLink { SessionsView() } label: { fila("Sesiones activas", icono: "iphone.gen3", color: JadeColor.petrol, flecha: true) }
                }

                grupo("Familia") {
                    NavigationLink { InviteView() } label: { fila("Invitar a otra persona", icono: "person.badge.plus", color: JadeColor.rose, flecha: true) }
                }

                grupo("Personalización") {
                    NavigationLink { ModulesSettingsView() } label: { fila("Módulos activos", icono: "square.grid.2x2", color: JadeColor.sage, flecha: true) }
                }

                grupo("Desarrollo") {
                    NavigationLink { TagsTestView() } label: { fila("Etiquetas de prueba", icono: "tag", color: JadeColor.sand, flecha: true) }
                    NavigationLink { HolaJadeView() } label: { fila("Diagnóstico técnico", icono: "stethoscope", color: JadeColor.sand, flecha: true) }
                }

                grupo("Tus datos") {
                    Button { confirmandoSalida = true } label: { fila("Cerrar sesión", icono: "rectangle.portrait.and.arrow.right", color: JadeColor.rose, destructivo: true) }
                        .buttonStyle(.plain)
                }

                Text("JadeHome · sin inteligencia artificial · tus datos no se usan para publicidad")
                    .font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary).frame(maxWidth: .infinity).multilineTextAlignment(.center)
            }
            .padding(.horizontal, JadeSpacing.screenMargin)
            .padding(.top, JadeSpacing.lg)
            .padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("¿Cerrar sesión?", isPresented: $confirmandoSalida, titleVisibility: .visible) {
            Button("Cerrar sesión", role: .destructive) { Task { await model.cerrarSesion() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borrarán los datos de este iPhone. Lo que ya esté sincronizado sigue en el servidor y volverá al entrar. Los cambios sin enviar se perderán.")
        }
        .onChange(of: ajustes.faceIDEnabled) { _, nuevo in model.bloqueo.isEnabled = nuevo }
        .alert("Tu nombre", isPresented: $editandoNombre) {
            TextField("Nombre", text: $nombreNuevo)
            Button("Guardar") { Task { try? await model.cambiarNombre(nombreNuevo.trimmingCharacters(in: .whitespaces)) } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var perfil: some View {
        Button { nombreNuevo = model.perfil?.nombre ?? ""; editandoNombre = true } label: {
            JadeCard(fill: JadeColor.jadeDeep) {
                HStack(spacing: JadeSpacing.sm) {
                    AvatarView(name: model.perfil?.nombre ?? "?", size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: model.perfil?.nombre ?? "").font(.jade(.title2)).foregroundStyle(JadeColor.cream)
                        Text(verbatim: model.perfil?.familia ?? "").font(.jade(.footnote)).foregroundStyle(JadeColor.cream.opacity(0.85))
                    }
                    Spacer()
                    Image(systemName: "pencil").foregroundStyle(JadeColor.cream)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Cambiar tu nombre")
    }

    private func grupo<C: View>(_ titulo: LocalizedStringKey, @ViewBuilder _ contenido: () -> C) -> some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text(titulo).jadeFont(.label).foregroundStyle(JadeColor.textSecondary)
            JadeCard { VStack(alignment: .leading, spacing: 0) { contenido() } }
        }
    }

    private func icono(_ nombre: String, _ color: Color) -> some View {
        Image(systemName: nombre).font(.system(size: 15, weight: .bold)).foregroundStyle(JadeColor.ink)
            .frame(width: 34, height: 34).background(color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(JadeColor.outline, lineWidth: 2) }
            .accessibilityHidden(true)
    }

    private func fila(_ titulo: LocalizedStringKey, icono nombre: String, color: Color, flecha: Bool = false, destructivo: Bool = false) -> some View {
        HStack(spacing: JadeSpacing.sm) {
            icono(nombre, color)
            Text(titulo).font(.jade(.callout).weight(.semibold)).foregroundStyle(destructivo ? JadeColor.danger : JadeColor.text)
            Spacer()
            if flecha { Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(JadeColor.textSecondary) }
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    private func interruptor(_ titulo: LocalizedStringKey, icono nombre: String, color: Color, valor: Binding<Bool>, detalle: LocalizedStringKey? = nil) -> some View {
        HStack(spacing: JadeSpacing.sm) {
            icono(nombre, color)
            VStack(alignment: .leading, spacing: 0) {
                Text(titulo).font(.jade(.callout).weight(.semibold)).foregroundStyle(JadeColor.text)
                if let detalle { Text(detalle).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary) }
            }
            Spacer()
            Toggle("", isOn: valor).labelsHidden().tint(JadeColor.jadeDeep)
        }
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }
}

struct ModulesSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var ajustes = model.ajustes
        List {
            ForEach(Modulo.allCases) { modulo in
                Toggle(isOn: Binding(
                    get: { ajustes.activeModules.contains(modulo) },
                    set: { if $0 { ajustes.activeModules.insert(modulo) } else { ajustes.activeModules.remove(modulo) } }
                )) { Label(modulo.titulo, systemImage: modulo.simbolo).font(.jade(.callout)) }
                .tint(JadeColor.jadeDeep)
            }
        }
        .navigationTitle("Módulos activos")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SessionsView: View {
    @Environment(AppModel.self) private var model
    @State private var sesiones: [SesionActiva]?
    @State private var error: AppError?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Sesiones activas").font(.custom(JadeFontFamily.bricolage, size: 30, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                if let error {
                    ErrorState(message: error.message) { Task { await cargar() } }
                } else if let sesiones {
                    ForEach(sesiones) { s in
                        JadeCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: s.dispositivo).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                                    Text(verbatim: s.esEsta ? "Este iPhone" : "Último uso: " + Regional.fecha(s.ultimoUso, estilo: .abbreviated)).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                                }
                                Spacer()
                                if !s.esEsta {
                                    Button("Cerrar") { Task { try? await model.api.cerrarSesion(id: s.id); await cargar() } }
                                        .font(.jade(.callout).weight(.bold)).foregroundStyle(JadeColor.danger)
                                        .frame(minWidth: JadeMetrics.minTapTarget, minHeight: JadeMetrics.minTapTarget)
                                }
                            }
                        }
                    }
                } else {
                    LoadingState(rows: 2)
                }
            }
            .padding(JadeSpacing.screenMargin)
            .padding(.bottom, 90)
        }
        .background(JadeColor.bg)
        .navigationBarTitleDisplayMode(.inline)
        .task { await cargar() }
    }

    private func cargar() async {
        do { sesiones = try await model.api.sesiones(); error = nil } catch { self.error = AppError.from(error) }
    }
}

/// Genera el código de invitación (lienzo «Invita a Helena»): ocho caracteres, 48 h, un solo uso.
struct InviteView: View {
    @Environment(AppModel.self) private var model
    @State private var invitacion: InvitacionCreada?
    @State private var error: AppError?
    @State private var generando = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Invitar").font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                Text("La otra persona creará su propia cuenta y entrará en «\(model.perfil?.familia ?? "")». Solo caben dos personas.")
                    .font(.jade(.body)).foregroundStyle(JadeColor.textTertiary)
                if let invitacion {
                    JadeCard(fill: JadeColor.rose) {
                        VStack(spacing: JadeSpacing.xs) {
                            Text("Código de invitación").jadeFont(.label).foregroundStyle(JadeColor.ink)
                            Text(verbatim: invitacion.codigo).font(.custom(JadeFontFamily.bricolage, size: 40, relativeTo: .largeTitle).weight(.heavy).monospaced())
                                .foregroundStyle(JadeColor.ink).textSelection(.enabled)
                            Text("Caduca \(Regional.fecha(invitacion.caduca, estilo: .abbreviated)) · \(Regional.hora(invitacion.caduca)) · un solo uso")
                                .font(.jade(.footnote)).foregroundStyle(JadeColor.ink)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    ShareLink(item: "Tu código de invitación para JadeHome: \(invitacion.codigo)") {
                        Label("Compartir invitación", systemImage: "square.and.arrow.up").font(.jade(.bodyStrong)).foregroundStyle(JadeColor.cream)
                            .frame(maxWidth: .infinity, minHeight: JadeMetrics.buttonHeight)
                            .background(JadeColor.ink, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusButton, style: .continuous))
                    }
                }
                if let error { Text(error.message).font(.jade(.footnote).weight(.semibold)).foregroundStyle(JadeColor.danger) }
                JadeButton(invitacion == nil ? "Generar código" : "Generar uno nuevo", variant: invitacion == nil ? .primary : .secondary) { Task { await generar() } }
                    .disabled(generando)
                Text("Un código nuevo anula el anterior.").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
            }
            .padding(JadeSpacing.screenMargin)
            .padding(.bottom, 90)
        }
        .background(JadeColor.bg)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func generar() async {
        generando = true; defer { generando = false }
        do { invitacion = try await model.api.crearInvitacion(); error = nil } catch { self.error = AppError.from(error) }
    }
}
