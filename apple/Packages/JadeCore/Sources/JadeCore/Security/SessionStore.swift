import Foundation

public struct SessionTokens: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var accessExpiresAt: Date

    public init(accessToken: String, refreshToken: String, accessExpiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.accessExpiresAt = accessExpiresAt
    }

    /// Se renueva con un margen para no mandar un token a punto de caducar.
    public func needsRefresh(now: Date = .now, margin: TimeInterval = 60) -> Bool {
        accessExpiresAt.timeIntervalSince(now) < margin
    }
}

/// Guarda la sesión en el Llavero. Nada de tokens en `UserDefaults`, SwiftData ni logs.
public final class SessionStore: Sendable {
    private let store: any SecretStore
    private static let key = "session.tokens"

    public init(store: any SecretStore) { self.store = store }

    public func load() -> SessionTokens? {
        guard let data = try? store.read(Self.key) else { return nil }
        return try? JSONDecoder().decode(SessionTokens.self, from: data)
    }

    public func save(_ tokens: SessionTokens) throws {
        try store.write(Self.key, try JSONEncoder().encode(tokens))
    }

    public func clear() throws { try store.delete(Self.key) }
}
