import SwiftUI

/// Tarjeta con contorno de 2 pt y sombra desplazada. Pulsable si recibe `action`.
public struct JadeCard<Content: View>: View {
    private let fill: Color
    private let action: (@MainActor () -> Void)?
    private let content: Content

    public init(
        fill: Color = JadeColor.surface,
        action: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.fill = fill
        self.action = action
        self.content = content()
    }

    public var body: some View {
        if let action {
            Button(action: action) { face }
                .buttonStyle(JadePressableStyle())
        } else {
            face
                .background {
                    RoundedRectangle(cornerRadius: JadeMetrics.radiusCard, style: .continuous)
                        .fill(JadeColor.shadow)
                        .offset(y: JadeMetrics.shadowOffsetCard)
                }
                .padding(.bottom, JadeMetrics.shadowOffsetCard)
        }
    }

    private var face: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(JadeSpacing.lg)
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            .contentShape(shape)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: JadeMetrics.radiusCard, style: .continuous)
    }
}
