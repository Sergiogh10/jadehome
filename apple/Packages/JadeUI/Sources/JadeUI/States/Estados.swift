import SwiftUI

/// Estado vacío: ilustración sencilla, una frase y un botón para crear el primer elemento.
public struct EmptyState: View {
    private let symbol: String
    private let title: LocalizedStringKey
    private let message: LocalizedStringKey
    private let actionTitle: LocalizedStringKey?
    private let action: (@MainActor () -> Void)?

    public init(
        symbol: String = "tray",
        title: LocalizedStringKey,
        message: LocalizedStringKey,
        actionTitle: LocalizedStringKey? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: JadeSpacing.sm) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(JadeColor.text)
                .frame(width: 96, height: 96)
                .background(JadeColor.sand, in: Circle())
                .overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                .accessibilityHidden(true)
            Text(title).font(.jade(.title2)).foregroundStyle(JadeColor.text).multilineTextAlignment(.center)
            Text(message).font(.jade(.footnote)).foregroundStyle(JadeColor.textTertiary).multilineTextAlignment(.center)
            if let actionTitle, let action {
                JadeButton(actionTitle, action: action).padding(.top, JadeSpacing.xs)
            }
        }
        .padding(JadeSpacing.xl)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

/// Esqueleto con la forma de las tarjetas: nada salta al cargar (sin spinners a pantalla completa).
public struct LoadingState: View {
    private let rows: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsar = false

    public init(rows: Int = 3) { self.rows = rows }

    public var body: some View {
        VStack(spacing: JadeSpacing.md) {
            ForEach(0..<rows, id: \.self) { _ in
                RoundedRectangle(cornerRadius: JadeMetrics.radiusCard, style: .continuous)
                    .fill(JadeColor.sand.opacity(0.45))
                    .frame(height: 84)
                    .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusCard, style: .continuous).strokeBorder(JadeColor.outline.opacity(0.12), lineWidth: JadeMetrics.borderWidth) }
            }
        }
        .opacity(pulsar ? 0.55 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulsar)
        .onAppear { pulsar = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("state.loading"))
    }
}

/// Tarjeta terracota con mensaje claro y «Reintentar».
public struct ErrorState: View {
    private let title: LocalizedStringKey
    private let message: LocalizedStringKey
    private let retry: @MainActor () -> Void

    public init(title: LocalizedStringKey = "state.error.title", message: LocalizedStringKey, retry: @escaping @MainActor () -> Void) {
        self.title = title
        self.message = message
        self.retry = retry
    }

    public var body: some View {
        JadeCard(fill: JadeColor.terracotta) {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 28)).foregroundStyle(JadeColor.ink).accessibilityHidden(true)
                Text(title).font(.jade(.title2)).foregroundStyle(JadeColor.ink)
                Text(message).font(.jade(.footnote)).foregroundStyle(JadeColor.ink)
                JadeButton("state.retry", variant: .dark, action: retry).padding(.top, JadeSpacing.xxs)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Banda superior: la app sigue funcionando sin conexión.
public struct OfflineBanner: View {
    private let pendingChanges: Int

    public init(pendingChanges: Int = 0) { self.pendingChanges = pendingChanges }

    public var body: some View {
        HStack(spacing: JadeSpacing.xs) {
            Image(systemName: "icloud.slash").font(.system(size: 15, weight: .bold)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("state.offline").font(.jade(.footnote).weight(.bold))
                if pendingChanges > 0 {
                    Text("state.offline.pending \(pendingChanges)").font(.jade(.footnote))
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(JadeColor.ink)
        .padding(.horizontal, JadeSpacing.md)
        .padding(.vertical, JadeSpacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(JadeColor.petrol)
        .overlay(alignment: .bottom) { Rectangle().fill(JadeColor.outline).frame(height: JadeMetrics.borderWidth) }
        .accessibilityElement(children: .combine)
    }
}

/// Dos versiones de un mismo dato y la elección de cuál conservar.
public struct ConflictBanner: View {
    private let title: LocalizedStringKey
    private let mine: String
    private let theirs: String
    private let keepMine: @MainActor () -> Void
    private let useTheirs: @MainActor () -> Void

    public init(title: LocalizedStringKey, mine: String, theirs: String, keepMine: @escaping @MainActor () -> Void, useTheirs: @escaping @MainActor () -> Void) {
        self.title = title
        self.mine = mine
        self.theirs = theirs
        self.keepMine = keepMine
        self.useTheirs = useTheirs
    }

    public var body: some View {
        JadeCard(fill: JadeColor.sun) {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                Text("state.conflict.label").jadeFont(.label).foregroundStyle(JadeColor.ink)
                Text(title).font(.jade(.title3)).foregroundStyle(JadeColor.ink)
                versionRow(label: "state.conflict.mine", value: mine, fill: JadeColor.surface)
                versionRow(label: "state.conflict.theirs", value: theirs, fill: JadeColor.rose)
                HStack(spacing: JadeSpacing.xs) {
                    JadeButton("state.conflict.keepMine", variant: .secondary, action: keepMine)
                    JadeButton("state.conflict.useTheirs", variant: .dark, action: useTheirs)
                }
            }
        }
    }

    private func versionRow(label: LocalizedStringKey, value: String, fill: Color) -> some View {
        HStack {
            Text(label).font(.jade(.footnote).weight(.bold))
            Text(verbatim: value).font(.jade(.footnote).weight(.bold))
            Spacer(minLength: 0)
        }
        .foregroundStyle(JadeColor.ink)
        .padding(JadeSpacing.xs + 2)
        .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
    }
}

/// Icono discreto de nube con flecha en los elementos aún no enviados.
public struct PendingSyncIcon: View {
    public init() {}
    public var body: some View {
        Image(systemName: "icloud.and.arrow.up")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(JadeColor.textSecondary)
            .accessibilityLabel(Text("state.pending"))
    }
}
