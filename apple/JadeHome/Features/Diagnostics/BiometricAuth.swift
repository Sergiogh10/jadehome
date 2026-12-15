import LocalAuthentication

enum BiometricAuth {
    enum Resultado: Sendable, Equatable {
        case correcto
        case cancelado
        case noDisponible
        case fallido
    }

    static func autenticar(motivo: String) async -> Resultado {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .noDisponible
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: motivo)
            return ok ? .correcto : .fallido
        } catch let error as LAError where error.code == .userCancel || error.code == .systemCancel || error.code == .appCancel {
            return .cancelado
        } catch {
            return .fallido
        }
    }
}
