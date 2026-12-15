import SwiftUI

public enum JadeButtonVariant: Sendable {
    /// Acción principal (lima).
    case primary
    /// Tinta con texto crema.
    case dark
    /// Superficie clara.
    case secondary

    var fill: Color {
        switch self {
        case .primary: JadeColor.lime
        case .dark: JadeColor.ink
        case .secondary: JadeColor.surface
        }
    }

    var foreground: Color {
        switch self {
        case .primary: JadeColor.ink
        // La superficie cambia con el modo: el texto también (en oscuro, tinta sobre superficie era invisible).
        case .secondary: JadeColor.text
        case .dark: JadeColor.cream
        }
    }
}

public struct JadeButton: View {
    private let title: LocalizedStringKey
    private let variant: JadeButtonVariant
    private let action: @MainActor () -> Void
    @Environment(\.isEnabled) private var isEnabled

    public init(
        _ title: LocalizedStringKey,
        variant: JadeButtonVariant = .primary,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.variant = variant
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(.jade(.bodyStrong))
                .foregroundStyle(variant.foreground)
                .frame(maxWidth: .infinity, minHeight: JadeMetrics.buttonHeight)
                .padding(.horizontal, JadeSpacing.lg)
                .background(variant.fill, in: shape)
                .overlay { shape.strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                .contentShape(shape)
        }
        .buttonStyle(JadePressableStyle(
            cornerRadius: JadeMetrics.radiusButton,
            shadowOffset: JadeMetrics.shadowOffsetButton
        ))
        .opacity(isEnabled ? 1 : 0.45)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: JadeMetrics.radiusButton, style: .continuous)
    }
}
