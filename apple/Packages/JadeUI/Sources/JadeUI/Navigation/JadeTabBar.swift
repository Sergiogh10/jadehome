import SwiftUI

public struct JadeTabItem<ID: Hashable & Sendable>: Identifiable {
    public let id: ID
    public let symbol: String
    public let label: LocalizedStringKey

    public init(id: ID, symbol: String, label: LocalizedStringKey) {
        self.id = id
        self.symbol = symbol
        self.label = label
    }
}

/// Barra flotante oscura con botones de 52 pt; el activo va en lima.
public struct JadeTabBar<ID: Hashable & Sendable>: View {
    private let items: [JadeTabItem<ID>]
    @Binding private var selection: ID

    public init(items: [JadeTabItem<ID>], selection: Binding<ID>) {
        self.items = items
        self._selection = selection
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let active = item.id == selection
                Button {
                    selection = item.id
                } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(active ? JadeColor.ink : JadeColor.cream)
                        .frame(width: 52, height: 52)
                        .background(active ? JadeColor.lime : .clear, in: Circle())
                        .frame(maxWidth: .infinity, minHeight: JadeMetrics.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.label)
                .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(.horizontal, JadeSpacing.xs)
        .padding(.vertical, JadeSpacing.xs)
        .background(JadeColor.ink, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        .sensoryFeedback(.selection, trigger: selection)
        .padding(.horizontal, JadeSpacing.screenMargin)
        // El margen va por dentro para que el velo toque el área segura y pueda llegar hasta el borde.
        .padding(.bottom, JadeSpacing.xxs)
        .background { velo }
    }

    /// Lo que pasa por debajo de la barra se ve difuminado: empieza suave algo por encima y llega hasta el borde inferior.
    private var velo: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .overlay(JadeColor.bg.opacity(0.6))
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.45)],
                               startPoint: .top, endPoint: .bottom)
            }
            .padding(.top, -JadeSpacing.xl)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
