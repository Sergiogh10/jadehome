import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing
@testable import JadeAPI

private final class Registro: @unchecked Sendable {
    private let lock = NSLock()
    private var _peticiones: [HTTPRequest] = []
    func añadir(_ r: HTTPRequest) { lock.withLock { _peticiones.append(r) } }
    var peticiones: [HTTPRequest] { lock.withLock { _peticiones } }
}

private struct TransporteFalso: ClientTransport {
    let registro: Registro
    /// Estados a devolver, en orden; el último se repite.
    let estados: [HTTPResponse.Status]
    let contador = Contador()

    final class Contador: @unchecked Sendable {
        private let lock = NSLock(); private var n = 0
        func siguiente() -> Int { lock.withLock { defer { n += 1 }; return n } }
    }

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        registro.añadir(request)
        let i = min(contador.siguiente(), estados.count - 1)
        var cabeceras = HTTPFields()
        cabeceras[.contentType] = "application/json"
        let cuerpo = estados[i] == .ok ? "[]" : #"{"error":{"code":"unauthorized","message":"No autorizado."}}"#
        return (HTTPResponse(status: estados[i], headerFields: cabeceras), HTTPBody(cuerpo))
    }
}

private actor Tokens: AccessTokenProvider {
    var actual: String? = "viejo"
    var renovaciones = 0
    var puedeRenovar = true
    func currentAccessToken() async throws -> String? { actual }
    func refreshAccessToken() async throws -> String? {
        guard puedeRenovar else { return nil }
        renovaciones += 1; actual = "nuevo"; return actual
    }
    func sinRenovacion() { puedeRenovar = false }
}

private func cliente(_ estados: [HTTPResponse.Status], tokens: Tokens?) -> (Client, Registro) {
    let r = Registro()
    let c = Client(
        serverURL: URL(string: "https://ejemplo.invalid")!,
        transport: TransporteFalso(registro: r, estados: estados),
        middlewares: [JHMiddleware(clientKey: "clave-de-prueba", tokens: tokens)]
    )
    return (c, r)
}

@Suite("Cliente generado y middleware")
struct ContratoTests {
    @Test("El cliente se genera con las operaciones del contrato")
    func operaciones() {
        _ = Operations.Login.self
        _ = Operations.SyncPush.self
        _ = Operations.SyncPull.self
        _ = Operations.AcceptInvitation.self
    }

    @Test("Toda petición lleva X-JH-Client; las públicas no llevan token")
    func cabecera() async throws {
        let tokens = Tokens()
        let (c, r) = cliente([.ok], tokens: tokens)
        _ = try? await c.getHealth()
        #expect(r.peticiones.first?.headerFields[HTTPField.Name("X-JH-Client")!] == "clave-de-prueba")
        #expect(r.peticiones.first?.headerFields[.authorization] == nil)
    }

    @Test("Las rutas con sesión llevan el token de acceso")
    func conToken() async throws {
        let (c, r) = cliente([.ok], tokens: Tokens())
        _ = try await c.listSessions()
        #expect(r.peticiones.first?.headerFields[.authorization] == "Bearer viejo")
    }

    @Test("Ante un 401 renueva el token una sola vez y reintenta")
    func renueva() async throws {
        let tokens = Tokens()
        let (c, r) = cliente([.unauthorized, .ok], tokens: tokens)
        _ = try await c.listSessions()
        #expect(r.peticiones.count == 2)
        #expect(r.peticiones.last?.headerFields[.authorization] == "Bearer nuevo")
        #expect(await tokens.renovaciones == 1)
    }

    @Test("Si la renovación ya no es posible, devuelve el 401 sin bucles")
    func sinRenovar() async throws {
        let tokens = Tokens()
        await tokens.sinRenovacion()
        let (c, r) = cliente([.unauthorized], tokens: tokens)
        let salida = try await c.listSessions()
        #expect(r.peticiones.count == 1)
        if case .unauthorized = salida {} else { Issue.record("Se esperaba 401") }
    }

    @Test("Un 401 persistente tras renovar no se reintenta más")
    func noBucle() async throws {
        let tokens = Tokens()
        let (c, r) = cliente([.unauthorized], tokens: tokens)
        _ = try await c.listSessions()
        #expect(r.peticiones.count == 2)
    }

    @Test("Decodifica las fechas con milisegundos que emite el servidor")
    func fechas() async throws {
        struct T: ClientTransport {
            func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
                var h = HTTPFields(); h[.contentType] = "application/json"
                let json = #"[{"id":"a","deviceName":"iPhone","createdAt":"2026-12-15T21:00:00.123Z","lastUsedAt":"2026-12-15T21:05:00.000Z","current":true}]"#
                return (HTTPResponse(status: .ok, headerFields: h), HTTPBody(json))
            }
        }
        let c = JadeAPIFactory.makeClient(baseURL: URL(string: "https://x.invalid")!, clientKey: "k", tokens: nil, transport: T())
        let lista = try await c.listSessions().ok.body.json
        #expect(lista.count == 1)
        #expect(abs(lista[0].createdAt.timeIntervalSince1970 - 1_797_368_400.123) < 0.01)
    }
}
