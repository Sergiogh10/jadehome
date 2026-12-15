import Foundation
import JadeAPI
import JadeCore

/// Guarda y renueva los tokens. Una sola renovación a la vez: las peticiones simultáneas con 401 comparten el resultado.
actor SessionManager: AccessTokenProvider {
    private let store: SessionStore
    private let refresher: Client
    private var enCurso: Task<String?, any Error>?
    private var cuandoSePierde: (@Sendable () async -> Void)?

    init(store: SessionStore, config: AppConfig) {
        self.store = store
        // Cliente sin token: la renovación no puede depender de sí misma.
        self.refresher = JadeAPIFactory.makeClient(baseURL: config.apiBaseURL, clientKey: config.clientKey, tokens: nil)
    }

    func alPerderLaSesion(_ accion: @escaping @Sendable () async -> Void) { cuandoSePierde = accion }

    var haySesion: Bool { store.load() != nil }
    var refreshToken: String? { store.load()?.refreshToken }

    func guardar(_ par: Components.Schemas.TokenPair) throws {
        try store.save(SessionTokens(
            accessToken: par.accessToken,
            refreshToken: par.refreshToken,
            accessExpiresAt: Date().addingTimeInterval(TimeInterval(par.expiresIn))
        ))
    }

    func borrar() { try? store.clear() }

    func currentAccessToken() async throws -> String? {
        guard let tokens = store.load() else { return nil }
        if tokens.needsRefresh() { return try await refreshAccessToken() ?? tokens.accessToken }
        return tokens.accessToken
    }

    func refreshAccessToken() async throws -> String? {
        if let enCurso { return try await enCurso.value }
        let tarea = Task<String?, any Error> { try await renovar() }
        enCurso = tarea
        defer { enCurso = nil }
        return try await tarea.value
    }

    private func renovar() async throws -> String? {
        guard let actual = store.load() else { return nil }
        let salida: Operations.Refresh.Output
        do {
            salida = try await refresher.refresh(.init(body: .json(.init(refreshToken: actual.refreshToken))))
        } catch {
            throw AppError.from(error) // sin red: se conserva la sesión
        }
        switch salida {
        case .ok(let ok):
            try guardar(try ok.body.json)
            return store.load()?.accessToken
        case .unauthorized:
            // El servidor ya no reconoce esta sesión (cerrada desde otro iPhone o por reutilización).
            try? store.clear()
            await cuandoSePierde?()
            return nil
        default:
            throw AppError.server
        }
    }
}
