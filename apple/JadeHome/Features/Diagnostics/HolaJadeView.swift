import SwiftUI
import JadeUI

struct HolaJadeView: View {
    @State private var model = HolaJadeModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                header
                tarjetaPulsable
                tarjetaTipografias
                tarjetaAPI
                tarjetaNotificacion
                tarjetaFaceID
                tarjetaAppGroup
            }
            .padding(.horizontal, JadeSpacing.screenMargin)
            .padding(.vertical, JadeSpacing.xl)
        }
        .background(JadeColor.bg.ignoresSafeArea())
        .foregroundStyle(JadeColor.text)
    }

    // MARK: - Secciones

    private var header: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("JadeHome · Fase 0")
                .jadeFont(.label)
                .foregroundStyle(JadeColor.textSecondary)
            Text("Hola, Jade")
                .jadeFont(.display)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text("Prueba técnica del entorno gratuito: fuentes, tarjeta, API, avisos y Face ID.")
                .jadeFont(.body)
                .foregroundStyle(JadeColor.textTertiary)
        }
        .padding(.bottom, JadeSpacing.xs)
    }

    private var tarjetaPulsable: some View {
        JadeCard(fill: JadeColor.lime, action: { model.pulsaciones += 1 }) {
            VStack(alignment: .leading, spacing: JadeSpacing.xxs) {
                Text("Tarjeta pulsable").jadeFont(.label)
                Text("Púlsame").jadeFont(.title2)
                Text("Baja 4 pt y la sombra pasa de 5 pt a 1 pt. Pulsada \(model.pulsaciones) veces.")
                    .jadeFont(.footnote)
            }
            .foregroundStyle(JadeColor.ink)
        }
        .accessibilityHint(Text("Cuenta una pulsación"))
    }

    private var tarjetaTipografias: some View {
        JadeCard {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                Text("Tipografías")
                    .jadeFont(.label)
                    .foregroundStyle(JadeColor.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text("48.230").font(.jade(.figureL))
                    Text(",15 €").font(.jade(.title1)).monospacedDigit()
                }
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                Text("Bricolage Grotesque · titulares y cifras")
                    .jadeFont(.footnote)
                    .foregroundStyle(JadeColor.textSecondary)
                Text("Inter para el texto de lectura, formularios y tablas: clara a cualquier tamaño.")
                    .jadeFont(.body)
                    .foregroundStyle(JadeColor.textTertiary)
                Text("«Nuestro pasaporte de aventuras»")
                    .jadeFont(.emotional)
                Text("Newsreader itálica · solo momentos emocionales")
                    .jadeFont(.footnote)
                    .foregroundStyle(JadeColor.textSecondary)
            }
        }
    }

    private var tarjetaAPI: some View {
        JadeCard(fill: JadeColor.petrol) {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                Text("API").jadeFont(.label)
                Text("Conexión con el servidor").jadeFont(.title3)
                Text(model.apiHost).jadeFont(.footnote)
                JadeButton("Llamar a /health") { Task { await model.llamarHealth() } }
                ResultadoView(estado: model.health)
            }
            .foregroundStyle(JadeColor.ink)
        }
    }

    private var tarjetaNotificacion: some View {
        JadeCard(fill: JadeColor.sun) {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                Text("Notificación local").jadeFont(.label)
                Text("Avísame dentro de 1 minuto").jadeFont(.title3)
                Text("Después cierra la app del todo: el aviso debe llegar igualmente.").jadeFont(.footnote)
                JadeButton("Programar aviso", variant: .dark) { Task { await model.programarNotificacion() } }
                ResultadoView(estado: model.notificacion)
            }
            .foregroundStyle(JadeColor.ink)
        }
    }

    private var tarjetaFaceID: some View {
        JadeCard(fill: JadeColor.jadeDeep) {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                Text("Face ID").jadeFont(.label).foregroundStyle(JadeColor.lime)
                Text("Desbloqueo biométrico").jadeFont(.title3)
                JadeButton("Probar Face ID") { Task { await model.probarFaceID() } }
                ResultadoView(estado: model.biometria)
            }
            .foregroundStyle(JadeColor.cream)
        }
    }

    private var tarjetaAppGroup: some View {
        JadeCard {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                Text("App Group").jadeFont(.label).foregroundStyle(JadeColor.textSecondary)
                Text("Comparte datos con el widget").jadeFont(.title3)
                Text("Necesario para el widget y la Share Extension. Con firma gratuita puede no estar disponible.")
                    .jadeFont(.footnote)
                    .foregroundStyle(JadeColor.textTertiary)
                JadeButton("Probar App Group", variant: .secondary) { model.probarAppGroup() }
                ResultadoView(estado: model.appGroup)
            }
        }
    }
}

/// Resultado de una prueba: icono + texto, nunca solo color.
private struct ResultadoView: View {
    let estado: PruebaEstado

    var body: some View {
        if estado.tipo != .ninguna {
            Label {
                Text(estado.texto).jadeFont(.callout)
            } icon: {
                Image(systemName: icono).fontWeight(.semibold)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var icono: String {
        switch estado.tipo {
        case .ninguna, .cargando: "ellipsis.circle"
        case .ok: "checkmark.circle.fill"
        case .aviso: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        }
    }
}
