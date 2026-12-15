import Foundation

/// Prueba de App Group (Fase 0): comprueba si la firma con Apple ID gratuito + SideStore lo permite.
/// Compartido por la app, el widget y la Share Extension.
enum JadeAppGroup {
    static let identifier = "group.com.sergiogarciaheras.jadehome"
    private static let key = "fase0.ultimoValor"

    /// `nil` si el sistema no concede el contenedor del grupo (sin entitlement o firma sin grupos).
    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    static var isAvailable: Bool { containerURL != nil }

    static func write(_ value: String) -> Bool {
        guard isAvailable, let defaults = UserDefaults(suiteName: identifier) else { return false }
        defaults.set(value, forKey: key)
        return true
    }

    static func read() -> String? {
        guard isAvailable else { return nil }
        return UserDefaults(suiteName: identifier)?.string(forKey: key)
    }
}
