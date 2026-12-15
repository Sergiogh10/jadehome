import SwiftUI

/// Forma, profundidad y espaciado (docs/DESIGN_TOKENS.md §3).
public enum JadeMetrics {
    public static let borderWidth: CGFloat = 2
    public static let radiusCard: CGFloat = 22
    public static let radiusLarge: CGFloat = 26
    public static let radiusButton: CGFloat = 16
    public static let radiusChip: CGFloat = 999
    public static let shadowOffsetCard: CGFloat = 5
    public static let shadowOffsetButton: CGFloat = 4
    /// Al pulsar, el elemento baja 4 pt y la sombra pasa de 5 pt a 1 pt.
    public static let pressTravel: CGFloat = 4
    public static let buttonHeight: CGFloat = 52
    public static let minTapTarget: CGFloat = 44
    public static let pressDuration: Double = 0.12
}

public enum JadeSpacing {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 20
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
    /// Margen lateral en iPhone.
    public static let screenMargin: CGFloat = 20
}
