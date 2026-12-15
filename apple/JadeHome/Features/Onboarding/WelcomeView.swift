import JadeUI
import SwiftUI

/// Bienvenida en tres pasos (lienzo «Bienvenida · iPhone»).
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var paso = 1

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.lg) {
            HStack {
                progreso
                Spacer()
                Button("Saltar") { model.terminarBienvenida() }
                    .font(.jade(.callout).weight(.bold)).foregroundStyle(JadeColor.text)
                    .frame(minWidth: JadeMetrics.minTapTarget, minHeight: JadeMetrics.minTapTarget)
            }
            ScrollView { contenido.frame(maxWidth: .infinity, alignment: .leading) }
                .scrollIndicators(.hidden)
            HStack(spacing: JadeSpacing.sm) {
                if paso > 1 {
                    Button { paso -= 1 } label: {
                        Image(systemName: "arrow.left").font(.system(size: 20, weight: .bold)).foregroundStyle(JadeColor.text)
                            .frame(width: 60, height: 60)
                            .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(JadeColor.outline, lineWidth: 2) }
                    }
                    .accessibilityLabel("Atrás")
                }
                JadeButton(paso == 3 ? "Entendido, vamos" : (paso == 2 ? "Entendido" : "Empezar"), variant: paso == 3 ? .dark : .primary) {
                    if paso < 3 { paso += 1 } else { model.terminarBienvenida() }
                }
            }
        }
        .padding(.horizontal, JadeSpacing.screenMargin)
        .padding(.bottom, JadeSpacing.lg)
    }

    private var progreso: some View {
        HStack(spacing: 6) {
            ForEach(1...3, id: \.self) { n in
                Capsule()
                    .fill(n <= paso ? JadeColor.text : .clear)
                    .overlay { Capsule().strokeBorder(JadeColor.text, lineWidth: 2) }
                    .frame(width: n == paso ? 34 : 10, height: 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Paso \(paso) de 3")
    }

    @ViewBuilder private var contenido: some View {
        switch paso {
        case 1:
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Image("IconoJade").resizable().scaledToFit().frame(width: 120, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(JadeColor.outline, lineWidth: 2) }
                    .accessibilityHidden(true)
                Text("Vuestra casa, en orden y con chispa").font(.custom(JadeFontFamily.bricolage, size: 42, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                Text("Compra, dinero, casa, Jade y viajes en un solo sitio. Lo de los dos, compartido. Lo tuyo, solo tuyo.")
                    .font(.jade(.body)).foregroundStyle(JadeColor.textTertiary)
            }
        case 2:
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Lo tuyo es tuyo. Lo vuestro, de los dos.").font(.custom(JadeFontFamily.bricolage, size: 38, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                JadeCard(fill: JadeColor.jadeDeep) {
                    VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                        Label("Personal", systemImage: "lock.fill").font(.jade(.title2)).foregroundStyle(JadeColor.cream)
                        Text("Tus cuentas, ahorros, notas y regalos secretos. La otra persona no los ve, nunca.").font(.jade(.callout)).foregroundStyle(JadeColor.cream)
                    }
                }
                JadeCard(fill: JadeColor.petrol) {
                    VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                        Label("Familia", systemImage: "person.2.fill").font(.jade(.title2)).foregroundStyle(JadeColor.ink)
                        Text("Compra, despensa, casa, tareas, Jade, gastos comunes y viajes. Lo veis y editáis los dos.").font(.jade(.callout)).foregroundStyle(JadeColor.ink)
                    }
                }
                Text("Siempre verás un candado o dos personas para saber dónde estás.").font(.jade(.footnote)).foregroundStyle(JadeColor.textTertiary)
            }
        default:
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Solo para vosotros").font(.custom(JadeFontFamily.bricolage, size: 38, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                Text("No hay registro abierto. Entra con tu cuenta o con el código de invitación que te haya pasado la otra persona.")
                    .font(.jade(.body)).foregroundStyle(JadeColor.textTertiary)
                JadeCard(fill: JadeColor.rose) {
                    VStack(alignment: .leading, spacing: JadeSpacing.xxs) {
                        Text("Código de invitación").jadeFont(.label).foregroundStyle(JadeColor.ink)
                        Text("Ocho caracteres · caduca en 48 h · un solo uso").font(.jade(.callout)).foregroundStyle(JadeColor.ink)
                    }
                }
                Text("Sin anuncios, sin inteligencia artificial y sin vender tus datos.").font(.jade(.footnote)).foregroundStyle(JadeColor.textTertiary)
            }
        }
    }
}
