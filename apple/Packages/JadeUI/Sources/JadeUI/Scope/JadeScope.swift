import SwiftUI

/// Ámbito de un registro tal y como lo muestra la interfaz. Lo mapea la app desde `JadeCore`.
public enum JadeScope: String, Sendable, CaseIterable {
    case personal
    case family

    var symbol: String { self == .personal ? "lock.fill" : "person.2.fill" }
    var tint: Color { self == .personal ? JadeColor.jadeDeep : JadeColor.petrol }
    var onTint: Color { self == .personal ? JadeColor.cream : JadeColor.ink }
    var title: LocalizedStringKey { self == .personal ? "scope.personal" : "scope.family" }
    var subtitle: LocalizedStringKey { self == .personal ? "scope.personal.detail" : "scope.family.detail" }
}

/// Insignia con candado (personal) o dos personas (familia). Siempre indica dónde estás.
public struct ScopeBadge: View {
    private let scope: JadeScope

    public init(_ scope: JadeScope) { self.scope = scope }

    public var body: some View {
        HStack(spacing: JadeSpacing.xxs) {
            Image(systemName: scope.symbol).font(.system(size: 11, weight: .bold))
            Text(scope.title).font(.jade(.label)).textCase(.uppercase)
        }
        .foregroundStyle(scope.onTint)
        .padding(.horizontal, JadeSpacing.xs + 2)
        .frame(minHeight: 24)
        .background(scope.tint, in: Capsule())
        .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: 1.5) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(scope.title))
    }
}

/// Control segmentado «Personal · privado» / «Familia · compartido».
public struct ScopeToggle: View {
    @Binding private var scope: JadeScope
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(scope: Binding<JadeScope>) { self._scope = scope }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(JadeScope.allCases, id: \.self) { option in
                segment(option)
            }
        }
        .padding(4)
        .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        .sensoryFeedback(.selection, trigger: scope)
        .accessibilityElement(children: .contain)
    }

    private func segment(_ option: JadeScope) -> some View {
        let selected = option == scope
        return Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.25)) { scope = option }
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: option.symbol).font(.system(size: 13, weight: .bold))
                    Text(option.title).font(.jade(.bodyStrong))
                }
                Text(option.subtitle).font(.jade(.footnote))
            }
            .foregroundStyle(selected ? option.onTint : JadeColor.text)
            .frame(maxWidth: .infinity, minHeight: JadeMetrics.minTapTarget + 8)
            .background(selected ? option.tint : .clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
