import Foundation
import HTTPTypes
import OpenAPIRuntime

/// Quien guarda la sesión. Lo implementa la app con el Llavero (`JadeCore.SessionStore`).
public protocol AccessTokenProvider: Sendable {
    /// Token de acceso vigente (renovándolo antes si va a caducar). `nil` si no hay sesión.
    func currentAccessToken() async throws -> String?
    /// Fuerza una renovación tras un 401. `nil` si ya no se puede renovar (sesión cerrada).
    func refreshAccessToken() async throws -> String?
}

extension HTTPField.Name {
    static let jhClient = HTTPField.Name("X-JH-Client")!
}

/// Añade `X-JH-Client` a todas las peticiones y el token a las que lo exigen; si el servidor responde 401,
/// renueva el token una vez y reintenta.
public struct JHMiddleware: ClientMiddleware {
    /// Operaciones públicas del contrato: no llevan token (login, refresh, invitación, recuperación y estado).
    static let sinToken: Set<String> = ["getHealth", "login", "refresh", "acceptInvitation", "recover"]

    private let clientKey: String
    private let tokens: (any AccessTokenProvider)?

    public init(clientKey: String, tokens: (any AccessTokenProvider)? = nil) {
        self.clientKey = clientKey
        self.tokens = tokens
    }

    public func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var peticion = request
        peticion.headerFields[.jhClient] = clientKey

        guard let tokens, !Self.sinToken.contains(operationID) else {
            return try await next(peticion, body, baseURL)
        }
        if let token = try await tokens.currentAccessToken() {
            peticion.headerFields[.authorization] = "Bearer \(token)"
        }
        let (respuesta, cuerpo) = try await next(peticion, body, baseURL)
        guard respuesta.status == .unauthorized,
              body == nil || body?.iterationBehavior == .multiple,
              let nuevo = try await tokens.refreshAccessToken() else {
            return (respuesta, cuerpo)
        }
        peticion.headerFields[.authorization] = "Bearer \(nuevo)"
        return try await next(peticion, body, baseURL)
    }
}
