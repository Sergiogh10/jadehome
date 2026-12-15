import SwiftUI
import JadeCore

/// Errores que ve la persona, con mensaje en español. Nunca incluyen tokens, correos ni cuerpos de respuesta.
enum AppError: Error, Equatable {
    case invalidCredentials
    case locked
    case invalidInvitation
    case invalidRecovery
    case familyFull
    case rateLimited
    case offline
    case unauthorized
    case forbidden
    case badRequest
    case server

    var message: LocalizedStringKey {
        switch self {
        case .invalidCredentials: "Correo o contraseña incorrectos."
        case .locked: "Demasiados intentos. Espera 15 minutos y vuelve a probar."
        case .invalidInvitation: "El código no es válido o ha caducado. Pide uno nuevo."
        case .invalidRecovery: "El código de recuperación no es correcto."
        case .familyFull: "La familia ya está completa."
        case .rateLimited: "Demasiadas peticiones. Espera un momento."
        case .offline: "Sin conexión. Inténtalo de nuevo cuando vuelvas a tener red."
        case .unauthorized: "Tu sesión ha caducado. Vuelve a entrar."
        case .forbidden: "No tienes permiso para hacer esto."
        case .badRequest: "Revisa los datos: alguno no es válido."
        case .server: "El servidor no responde bien. Inténtalo más tarde."
        }
    }

    /// Traduce un fallo de red de `URLSession` (a través del cliente generado) a «sin conexión» o error de servidor.
    static func from(_ error: any Error) -> AppError {
        if let app = error as? AppError { return app }
        if let sync = error as? SyncError {
            switch sync {
            case .offline: return .offline
            case .unauthorized: return .unauthorized
            case .forbidden: return .forbidden
            case .server: return .server
            }
        }
        let descripcion = String(describing: error)
        let codigos = ["notConnectedToInternet", "networkConnectionLost", "timedOut", "cannotConnectToHost", "cannotFindHost", "dataNotAllowed", "-1009", "-1001", "-1004", "-1005"]
        return codigos.contains { descripcion.contains($0) } ? .offline : .server
    }
}
