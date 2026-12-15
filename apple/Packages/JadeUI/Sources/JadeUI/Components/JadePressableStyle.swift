import SwiftUI

/// Firma del sistema: el elemento baja 4 pt y la sombra desplazada pasa de 5 pt a 1 pt.
/// Se usa en todo lo pulsable (`JadeCard`, `JadeButton`).
public struct JadePressableStyle: ButtonStyle {
    let cornerRadius: CGFloat
    let shadowOffset: CGFloat

    public init(
        cornerRadius: CGFloat = JadeMetrics.radiusCard,
        shadowOffset: CGFloat = JadeMetrics.shadowOffsetCard
    ) {
        self.cornerRadius = cornerRadius
        self.shadowOffset = shadowOffset
    }

    public func makeBody(configuration: Configuration) -> some View {
        PressableBody(configuration: configuration, cornerRadius: cornerRadius, shadowOffset: shadowOffset)
    }

    private struct PressableBody: View {
        let configuration: ButtonStyleConfiguration
        let cornerRadius: CGFloat
        let shadowOffset: CGFloat
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let pressed = configuration.isPressed
            // Con «Reducir movimiento» no hay desplazamiento: solo un cambio de opacidad de 120 ms.
            let travel = reduceMotion ? 0 : min(JadeMetrics.pressTravel, shadowOffset)
            configuration.label
                .offset(y: pressed ? travel : 0)
                .opacity(pressed && reduceMotion ? 0.85 : 1)
                .background {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(JadeColor.shadow)
                        .offset(y: shadowOffset)
                }
                .padding(.bottom, shadowOffset)
                .animation(.easeOut(duration: JadeMetrics.pressDuration), value: pressed)
                .sensoryFeedback(.impact(weight: .light), trigger: pressed) { _, new in new }
        }
    }
}
