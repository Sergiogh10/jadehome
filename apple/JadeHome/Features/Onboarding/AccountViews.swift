import JadeUI
import SwiftUI

/// Contenedor común de las pantallas de cuenta: título, texto y contenido desplazable.
private struct PantallaCuenta<Contenido: View>: View {
    let titulo: LocalizedStringKey
    let texto: LocalizedStringKey?
    @ViewBuilder let contenido: Contenido

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(titulo).font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                if let texto { Text(texto).font(.jade(.body)).foregroundStyle(JadeColor.textTertiary) }
                contenido
            }
            .padding(JadeSpacing.screenMargin)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(JadeColor.bg)
    }
}

private struct MensajeDeError: View {
    let error: AppError?
    var body: some View {
        if let error {
            Text(error.message).font(.jade(.footnote).weight(.semibold)).foregroundStyle(JadeColor.danger)
                .accessibilityAddTraits(.isStaticText)
        }
    }
}

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var password = ""
    @State private var error: AppError?
    @State private var enviando = false

    var body: some View {
        PantallaCuenta(titulo: "Entrar", texto: "Con tu correo y tu contraseña. Los datos se guardan en tu iPhone y se sincronizan con vuestra familia.") {
            JadeTextField("Correo", text: $email, keyboard: .emailAddress, contentType: .username)
            JadeTextField("Contraseña", text: $password, secure: true, contentType: .password)
            MensajeDeError(error: error)
            JadeButton(enviando ? "Entrando…" : "Entrar") { Task { await entrar() } }
                .disabled(enviando || email.isEmpty || password.isEmpty)
            NavigationLink { AcceptInvitationView() } label: { enlace("Tengo un código de invitación") }
            NavigationLink { RecoverView() } label: { enlace("He olvidado mi contraseña") }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func enlace(_ texto: LocalizedStringKey) -> some View {
        Text(texto).font(.jade(.callout).weight(.bold)).foregroundStyle(JadeColor.jadeDeep)
            .frame(maxWidth: .infinity, minHeight: JadeMetrics.minTapTarget)
    }

    private func entrar() async {
        enviando = true; error = nil
        defer { enviando = false }
        do { try await model.iniciarSesion(email: email.trimmingCharacters(in: .whitespaces), password: password) }
        catch { self.error = AppError.from(error) }
    }
}

struct AcceptInvitationView: View {
    @Environment(AppModel.self) private var model
    @State private var codigo = ""
    @State private var nombre = ""
    @State private var email = ""
    @State private var password = ""
    @State private var repetida = ""
    @State private var error: AppError?
    @State private var enviando = false

    private var contraseñaValida: Bool { password.count >= 12 && password == repetida }

    var body: some View {
        PantallaCuenta(titulo: "Aceptar invitación", texto: "Crea tu cuenta con el código que te ha pasado la otra persona. Se usa una sola vez.") {
            JadeTextField("Código de invitación", text: $codigo, capitalization: .characters)
            JadeTextField("Tu nombre", text: $nombre, contentType: .givenName, capitalization: .words)
            JadeTextField("Correo", text: $email, keyboard: .emailAddress, contentType: .username)
            JadeTextField("Contraseña (mínimo 12 caracteres)", text: $password, secure: true, contentType: .newPassword)
            JadeTextField("Repite la contraseña", text: $repetida, secure: true, contentType: .newPassword)
            if !password.isEmpty && !repetida.isEmpty && password != repetida {
                Text("Las contraseñas no coinciden.").font(.jade(.footnote).weight(.semibold)).foregroundStyle(JadeColor.danger)
            }
            MensajeDeError(error: error)
            JadeButton(enviando ? "Creando cuenta…" : "Crear cuenta") { Task { await crear() } }
                .disabled(enviando || codigo.count < 8 || nombre.isEmpty || email.isEmpty || !contraseñaValida)
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func crear() async {
        enviando = true; error = nil
        defer { enviando = false }
        do {
            try await model.aceptarInvitacion(
                codigo: codigo.uppercased().filter { !$0.isWhitespace && $0 != "-" },
                email: email.trimmingCharacters(in: .whitespaces), password: password, nombre: nombre.trimmingCharacters(in: .whitespaces)
            )
        } catch { self.error = AppError.from(error) }
    }
}

struct RecoverView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var codigo = ""
    @State private var password = ""
    @State private var error: AppError?
    @State private var enviando = false

    var body: some View {
        PantallaCuenta(titulo: "Recuperar el acceso", texto: "Usa el código de recuperación de 24 caracteres que guardaste al crear la cuenta. Se cerrarán todas tus sesiones y recibirás un código nuevo.") {
            JadeTextField("Correo", text: $email, keyboard: .emailAddress, contentType: .username)
            JadeTextField("Código de recuperación", text: $codigo, capitalization: .characters)
            JadeTextField("Contraseña nueva (mínimo 12 caracteres)", text: $password, secure: true, contentType: .newPassword)
            MensajeDeError(error: error)
            JadeButton(enviando ? "Recuperando…" : "Recuperar") { Task { await recuperar() } }
                .disabled(enviando || email.isEmpty || codigo.count < 24 || password.count < 12)
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func recuperar() async {
        enviando = true; error = nil
        defer { enviando = false }
        do {
            try await model.recuperar(
                email: email.trimmingCharacters(in: .whitespaces),
                codigo: codigo.uppercased().filter { !$0.isWhitespace && $0 != "-" }, nuevaPassword: password
            )
        } catch { self.error = AppError.from(error) }
    }
}

/// El código se muestra una sola vez: hasta confirmar que está guardado no se puede seguir.
struct RecoveryCodeView: View {
    @Environment(AppModel.self) private var model
    let code: String
    @State private var guardado = false

    var body: some View {
        PantallaCuenta(titulo: "Guarda tu código de recuperación", texto: "Es la única forma de volver a entrar si olvidas la contraseña. No se puede volver a ver. Guárdalo en tu gestor de contraseñas.") {
            JadeCard(fill: JadeColor.sun) {
                VStack(spacing: JadeSpacing.xs) {
                    Text("Código de recuperación").jadeFont(.label).foregroundStyle(JadeColor.ink)
                    Text(verbatim: agrupado)
                        .font(.custom(JadeFontFamily.bricolage, size: 26, relativeTo: .title).weight(.heavy).monospaced())
                        .foregroundStyle(JadeColor.ink).multilineTextAlignment(.center).textSelection(.enabled)
                        .accessibilityLabel(Text(verbatim: code.map(String.init).joined(separator: " ")))
                }
                .frame(maxWidth: .infinity)
            }
            ShareLink(item: code) {
                Label("Copiar o guardar", systemImage: "square.and.arrow.up").font(.jade(.callout).weight(.bold)).foregroundStyle(JadeColor.jadeDeep)
                    .frame(maxWidth: .infinity, minHeight: JadeMetrics.minTapTarget)
            }
            Toggle(isOn: $guardado) { Text("Lo he guardado en un lugar seguro").font(.jade(.callout).weight(.semibold)).foregroundStyle(JadeColor.text) }
                .tint(JadeColor.jadeDeep)
            JadeButton("Continuar") { Task { await model.codigoGuardado() } }.disabled(!guardado)
        }
    }

    /// Bloques de cuatro para leerlo y copiarlo sin errores.
    private var agrupado: String {
        stride(from: 0, to: code.count, by: 4).map { String(code.dropFirst($0).prefix(4)) }.joined(separator: " ")
    }
}

struct ModulesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var ajustes = model.ajustes
        PantallaCuenta(titulo: "¿Qué queréis usar?", texto: "Activa solo lo que necesitéis. Puedes cambiarlo cuando quieras en Ajustes.") {
            VStack(spacing: JadeSpacing.xs) {
                ForEach(Modulo.allCases) { modulo in
                    let activo = ajustes.activeModules.contains(modulo)
                    Button {
                        if activo { ajustes.activeModules.remove(modulo) } else { ajustes.activeModules.insert(modulo) }
                    } label: {
                        HStack(spacing: JadeSpacing.sm) {
                            Image(systemName: modulo.simbolo).font(.system(size: 18, weight: .semibold)).foregroundStyle(JadeColor.ink)
                                .frame(width: 38, height: 38)
                                .background(activo ? JadeColor.lime : JadeColor.sand, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(JadeColor.outline, lineWidth: 2) }
                            Text(modulo.titulo).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                            Spacer()
                            Image(systemName: activo ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(activo ? JadeColor.jadeDeep : JadeColor.textSecondary)
                        }
                        .padding(JadeSpacing.sm)
                        .frame(minHeight: JadeMetrics.minTapTarget + 8)
                        .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(JadeColor.outline, lineWidth: 2) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(activo ? .isSelected : [])
                }
            }
            JadeButton("Continuar") { model.modulosElegidos() }.disabled(ajustes.activeModules.isEmpty)
        }
    }
}
