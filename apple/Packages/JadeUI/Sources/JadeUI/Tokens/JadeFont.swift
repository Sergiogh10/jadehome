import SwiftUI

/// Escala tipográfica (docs/DESIGN_TOKENS.md §2). Dynamic Type con `relativeTo`.
public enum JadeFontStyle: Sendable {
    case display, figureXL, figureL, title1, title2, title3
    case body, bodyStrong, callout, footnote, label, emotional
}

public enum JadeFontFamily {
    public static let bricolage = "Bricolage Grotesque"
    public static let inter = "Inter"
    public static let newsreader = "Newsreader"
}

extension Font {
    public static func jade(_ style: JadeFontStyle) -> Font {
        switch style {
        case .display:
            .custom(JadeFontFamily.bricolage, size: 56, relativeTo: .largeTitle).weight(.heavy)
        case .figureXL:
            .custom(JadeFontFamily.bricolage, size: 56, relativeTo: .largeTitle).weight(.heavy).monospacedDigit()
        case .figureL:
            .custom(JadeFontFamily.bricolage, size: 40, relativeTo: .largeTitle).weight(.heavy).monospacedDigit()
        case .title1:
            .custom(JadeFontFamily.bricolage, size: 28, relativeTo: .title).weight(.heavy)
        case .title2:
            .custom(JadeFontFamily.bricolage, size: 22, relativeTo: .title2).weight(.bold)
        case .title3:
            .custom(JadeFontFamily.bricolage, size: 18, relativeTo: .title3).weight(.bold)
        case .body:
            .custom(JadeFontFamily.inter, size: 16, relativeTo: .body)
        case .bodyStrong:
            .custom(JadeFontFamily.inter, size: 16, relativeTo: .body).weight(.semibold)
        case .callout:
            .custom(JadeFontFamily.inter, size: 15, relativeTo: .callout).weight(.medium)
        case .footnote:
            .custom(JadeFontFamily.inter, size: 13, relativeTo: .footnote)
        case .label:
            .custom(JadeFontFamily.inter, size: 12, relativeTo: .caption).weight(.bold)
        case .emotional:
            .custom(JadeFontFamily.newsreader, size: 24, relativeTo: .title3).italic()
        }
    }
}

extension View {
    /// Aplica estilo tipográfico; `label` va en mayúsculas con tracking +8 %.
    public func jadeFont(_ style: JadeFontStyle) -> some View {
        modifier(JadeFontModifier(style: style))
    }
}

private struct JadeFontModifier: ViewModifier {
    let style: JadeFontStyle

    func body(content: Content) -> some View {
        switch style {
        case .display:
            content.font(.jade(style)).tracking(-1.7)
        case .label:
            content.font(.jade(style)).tracking(1).textCase(.uppercase)
        default:
            content.font(.jade(style))
        }
    }
}
