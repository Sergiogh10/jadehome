import JadeUI
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            JadeColor.bg.ignoresSafeArea()
            switch model.fase {
            case .arrancando:
                ProgressView().tint(JadeColor.text)
            case .bienvenida:
                WelcomeView()
            case .sinSesion:
                NavigationStack { LoginView() }
            case .codigoRecuperacion(let codigo):
                RecoveryCodeView(code: codigo)
            case .elegirModulos:
                ModulesView()
            case .lista:
                MainView()
            }
            // Velo y bloqueo solo con sesión: sin cuenta no hay nada que proteger.
            if model.fase == .lista {
                if model.bloqueo.isLocked { LockView() }
                else if model.bloqueo.showVeil { VeilView() }
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.fase)
    }
}

/// Cubre el contenido cuando la app no está activa (selector de apps, centro de control).
struct VeilView: View {
    var body: some View {
        ZStack {
            JadeColor.jadeDeep.ignoresSafeArea()
            Image(systemName: "lock.fill").font(.system(size: 36)).foregroundStyle(JadeColor.lime)
        }
        .accessibilityHidden(true)
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var model
    @State private var fallo = false

    var body: some View {
        ZStack {
            JadeColor.jadeDeep.ignoresSafeArea()
            VStack(spacing: JadeSpacing.md) {
                Image(systemName: "faceid")
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(JadeColor.lime)
                    .frame(width: 84, height: 84)
                    .overlay { Circle().strokeBorder(JadeColor.lime, lineWidth: 3) }
                    .accessibilityHidden(true)
                Text("Mira a la pantalla para entrar").font(.jade(.title2)).foregroundStyle(JadeColor.cream).multilineTextAlignment(.center)
                Text("Las finanzas y los datos personales se bloquean cuando no usas la app.")
                    .font(.jade(.footnote)).foregroundStyle(JadeColor.cream.opacity(0.8)).multilineTextAlignment(.center)
                if fallo {
                    Text("No se ha podido comprobar. Inténtalo de nuevo.").font(.jade(.footnote)).foregroundStyle(JadeColor.sun)
                }
                Button { Task { await desbloquear() } } label: {
                    Text("Usar Face ID o código").font(.jade(.bodyStrong)).foregroundStyle(JadeColor.lime)
                        .frame(maxWidth: .infinity, minHeight: JadeMetrics.buttonHeight)
                        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton, style: .continuous).strokeBorder(JadeColor.lime, lineWidth: 2) }
                }
            }
            .padding(JadeSpacing.xl)
        }
        .task { await desbloquear() }
    }

    private func desbloquear() async {
        fallo = !(await model.bloqueo.unlock(reason: "Desbloquea JadeHome"))
    }
}
