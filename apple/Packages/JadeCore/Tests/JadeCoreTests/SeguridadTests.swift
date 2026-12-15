import Foundation
import Testing
@testable import JadeCore

@Suite("Sesión en el Llavero")
struct SessionTests {
    @Test("Guarda, recupera y borra los tokens")
    func ciclo() throws {
        let store = SessionStore(store: MemorySecretStore())
        #expect(store.load() == nil)
        let t = SessionTokens(accessToken: "a", refreshToken: "r", accessExpiresAt: Date(timeIntervalSince1970: 1000))
        try store.save(t)
        #expect(store.load() == t)
        try store.clear()
        #expect(store.load() == nil)
    }

    @Test("Pide renovar el token con un minuto de margen")
    func renovacion() {
        let ahora = Date(timeIntervalSince1970: 1000)
        #expect(SessionTokens(accessToken: "", refreshToken: "", accessExpiresAt: ahora.addingTimeInterval(30)).needsRefresh(now: ahora))
        #expect(!SessionTokens(accessToken: "", refreshToken: "", accessExpiresAt: ahora.addingTimeInterval(600)).needsRefresh(now: ahora))
    }
}

private struct Falso: Authenticating {
    let acepta: Bool
    func authenticate(reason: String) async -> Bool { acepta }
}

private final class Reloj: @unchecked Sendable {
    var ahora = Date(timeIntervalSince1970: 0)
}

@MainActor
@Suite("Bloqueo de la app")
struct AppLockTests {
    @Test("Arranca bloqueada y se desbloquea solo si la autenticación acierta")
    func desbloqueo() async {
        let ko = AppLock(authenticator: Falso(acepta: false))
        #expect(ko.isLocked)
        #expect(await ko.unlock() == false)
        #expect(ko.isLocked)
        let ok = AppLock(authenticator: Falso(acepta: true))
        #expect(await ok.unlock())
        #expect(!ok.isLocked)
    }

    @Test("Se bloquea al volver tras el tiempo configurado, no antes")
    func tiempo() async {
        let reloj = Reloj()
        let lock = AppLock(lockAfter: 300, authenticator: Falso(acepta: true), now: { reloj.ahora })
        await lock.unlock()
        lock.didEnterBackground()
        reloj.ahora = reloj.ahora.addingTimeInterval(60)
        lock.didBecomeActive()
        #expect(!lock.isLocked)
        lock.didEnterBackground()
        reloj.ahora = reloj.ahora.addingTimeInterval(301)
        lock.didBecomeActive()
        #expect(lock.isLocked)
    }

    @Test("Tras iniciar sesión no pide Face ID otra vez")
    func recienIdentificado() {
        let lock = AppLock(authenticator: Falso(acepta: false))
        #expect(lock.isLocked)
        lock.markUnlocked()
        #expect(!lock.isLocked)
    }

    @Test("Muestra el velo en segundo plano y lo quita al volver")
    func velo() async {
        let lock = AppLock(authenticator: Falso(acepta: true))
        await lock.unlock()
        lock.didBecomeInactive()
        #expect(lock.showVeil)
        lock.didBecomeActive()
        #expect(!lock.showVeil)
    }

    @Test("Con el bloqueo desactivado nunca bloquea ni vela")
    func desactivado() {
        let lock = AppLock(isEnabled: false)
        lock.didEnterBackground()
        lock.didBecomeActive()
        #expect(!lock.isLocked && !lock.showVeil)
    }
}
