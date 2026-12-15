import Foundation
import Security

/// Almacén de secretos. En la app es el Llavero; en tests, memoria.
public protocol SecretStore: Sendable {
    func read(_ key: String) throws -> Data?
    func write(_ key: String, _ value: Data) throws
    func delete(_ key: String) throws
}

public struct KeychainError: Error, Equatable { public let status: OSStatus }

/// Llavero con `AfterFirstUnlockThisDeviceOnly`: no se copia a otros dispositivos ni a copias de seguridad.
public struct KeychainSecretStore: SecretStore {
    private let service: String

    public init(service: String = "com.sergiogarciaheras.jadehome") { self.service = service }

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
    }

    public func read(_ key: String) throws -> Data? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        return out as? Data
    }

    public func write(_ key: String, _ value: Data) throws {
        let atributos: [String: Any] = [
            kSecValueData as String: value,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query(key) as CFDictionary, atributos as CFDictionary)
        if status == errSecItemNotFound {
            let añadido = SecItemAdd(query(key).merging(atributos) { $1 } as CFDictionary, nil)
            guard añadido == errSecSuccess else { throw KeychainError(status: añadido) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }

    public func delete(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

public final class MemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var datos: [String: Data] = [:]
    public init() {}
    public func read(_ key: String) throws -> Data? { lock.withLock { datos[key] } }
    public func write(_ key: String, _ value: Data) throws { lock.withLock { datos[key] = value } }
    public func delete(_ key: String) throws { lock.withLock { _ = datos.removeValue(forKey: key) } }
}
