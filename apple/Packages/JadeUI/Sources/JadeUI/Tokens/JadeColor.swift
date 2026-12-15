import SwiftUI
import UIKit

/// Colores del «Lenguaje vivo v2» (docs/DESIGN_TOKENS.md §1). Claro / oscuro.
public enum JadeColor {
    // Superficies y texto
    public static let bg = Color(light: 0xF4F1E8, dark: 0x0F1311)
    public static let surface = Color(light: 0xFFFDF8, dark: 0x1A201D)
    public static let outline = Color(light: 0x1D2420, dark: 0x3A4540)
    public static let shadow = Color(light: 0x1D2420, dark: 0x000000)
    public static let text = Color(light: 0x1D2420, dark: 0xEEF0EA)
    public static let textSecondary = Color(light: 0x5C5A52, dark: 0xA3AAA2)
    public static let textTertiary = Color(light: 0x44443E, dark: 0xC3C8C0)
    public static let dataPanel = Color(light: 0x1D2420, dark: 0x070908)
    /// Texto sobre bloques de color: no cambia en oscuro.
    public static let ink = Color(light: 0x1D2420, dark: 0x1D2420)
    public static let cream = Color(light: 0xFFF7E6, dark: 0xFFF7E6)

    // Bloques de color
    public static let lime = Color(light: 0xCDEB9B, dark: 0xC2E28C)
    public static let limePressed = Color(light: 0xB5D98A, dark: 0xAAD07D)
    public static let jadeDeep = Color(light: 0x244C3D, dark: 0x1E3B30)
    public static let sage = Color(light: 0xA8BDA9, dark: 0x93AA95)
    public static let sand = Color(light: 0xE8DCC4, dark: 0xD1C5AE)
    public static let terracotta = Color(light: 0xF0B89E, dark: 0xDFA58B)
    public static let rose = Color(light: 0xE9BFCB, dark: 0xD3A8B5)
    public static let petrol = Color(light: 0xB4CEDA, dark: 0x9CB8C5)
    public static let sun = Color(light: 0xF2C85B, dark: 0xDDB44A)
    /// Acciones destructivas (lienzo «Estados»).
    public static let danger = Color(light: 0xA3453A, dark: 0xA3453A)
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
