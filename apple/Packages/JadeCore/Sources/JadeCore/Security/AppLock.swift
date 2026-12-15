import Foundation
import LocalAuthentication
import Observation

public protocol Authenticating: Sendable {
    func authenticate(reason: String) async -> Bool
}

/// Face ID / código del dispositivo con `LocalAuthentication`.
public struct BiometricAuthenticator: Authenticating {
    public init() {}
    public func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

/// Bloqueo de la app: pasa a bloqueada tras `lockAfter` en segundo plano y muestra un velo mientras no está activa.
@MainActor @Observable
public final class AppLock {
    public private(set) var isLocked: Bool
    /// Velo sobre el contenido mientras la app no está activa (selector de apps, centro de control).
    public private(set) var showVeil = false
    public var isEnabled: Bool
    public var lockAfter: TimeInterval

    private var backgroundedAt: Date?
    private let authenticator: any Authenticating
    private let now: @Sendable () -> Date

    public init(
        isEnabled: Bool = true,
        lockAfter: TimeInterval = 5 * 60,
        authenticator: any Authenticating = BiometricAuthenticator(),
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.isEnabled = isEnabled
        self.lockAfter = lockAfter
        self.authenticator = authenticator
        self.now = now
        self.isLocked = isEnabled // arranca bloqueada
    }

    public func didEnterBackground() {
        guard isEnabled else { return }
        backgroundedAt = now()
        showVeil = true
    }

    public func didBecomeInactive() { if isEnabled { showVeil = true } }

    public func didBecomeActive() {
        showVeil = false
        guard isEnabled else { isLocked = false; return }
        if let desde = backgroundedAt, now().timeIntervalSince(desde) >= lockAfter { isLocked = true }
        backgroundedAt = nil
    }

    @discardableResult
    public func unlock(reason: String = "Desbloquea JadeHome") async -> Bool {
        guard isLocked else { return true }
        guard await authenticator.authenticate(reason: reason) else { return false }
        isLocked = false
        return true
    }

    /// Tras iniciar sesión la persona acaba de identificarse: no se pide Face ID otra vez.
    public func markUnlocked() { isLocked = false; backgroundedAt = nil }

    /// Al cerrar sesión no hace falta pedir Face ID de nuevo.
    public func reset() { isLocked = isEnabled; backgroundedAt = nil; showVeil = false }
}
