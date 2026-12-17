import Foundation
import JadeAPI
import JadeCore
import OpenAPIRuntime

struct Miembro: Identifiable, Equatable, Sendable, Codable {
    let id: String
    let nombre: String
    let esPropietario: Bool
    let color: String
}

struct Perfil: Equatable, Sendable, Codable {
    let userId: String
    let email: String
    let nombre: String
    let familiaId: String
    let familia: String
    let miembros: [Miembro]
}

struct CompraTerminada: Equatable, Sendable {
    let totalCents: Int64
    let itemCount: Int
}

struct SesionActiva: Identifiable, Equatable, Sendable {
    let id: String
    let dispositivo: String
    let ultimoUso: Date
    let esEsta: Bool
}

struct CuentaCreada: Sendable { let codigoRecuperacion: String }
struct InvitacionCreada: Sendable { let codigo: String; let caduca: Date }

/// Única puerta hacia el cliente generado: traduce a tipos de la app y errores en español.
/// También es el transporte del motor de sync.
struct APIGateway: SyncTransport {
    private let client: Client
    private let sesion: SessionManager

    init(config: AppConfig, sesion: SessionManager) {
        self.sesion = sesion
        self.client = JadeAPIFactory.makeClient(baseURL: config.apiBaseURL, clientKey: config.clientKey, tokens: sesion)
    }

    private static var dispositivo: String { "iPhone" }

    // MARK: Cuenta

    func login(email: String, password: String) async throws {
        do {
            let salida = try await client.login(.init(body: .json(.init(email: email, password: password, deviceName: Self.dispositivo))))
            switch salida {
            case .ok(let ok): try await sesion.guardar(try ok.body.json)
            case .unauthorized: throw AppError.invalidCredentials
            case .code423: throw AppError.locked
            case .tooManyRequests: throw AppError.rateLimited
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    func aceptarInvitacion(codigo: String, email: String, password: String, nombre: String) async throws -> CuentaCreada {
        do {
            let salida = try await client.acceptInvitation(.init(body: .json(.init(
                code: codigo, email: email, password: password, displayName: nombre, deviceName: Self.dispositivo
            ))))
            switch salida {
            case .created(let ok):
                let cuenta = try ok.body.json
                try await sesion.guardar(cuenta.tokens)
                return CuentaCreada(codigoRecuperacion: cuenta.recoveryCode)
            case .badRequest: throw AppError.badRequest
            case .forbidden: throw AppError.invalidInvitation
            case .tooManyRequests: throw AppError.rateLimited
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    func recuperar(email: String, codigo: String, nuevaPassword: String) async throws -> CuentaCreada {
        do {
            let salida = try await client.recover(.init(body: .json(.init(email: email, recoveryCode: codigo, newPassword: nuevaPassword))))
            switch salida {
            case .ok(let ok): return CuentaCreada(codigoRecuperacion: try ok.body.json.recoveryCode)
            case .badRequest: throw AppError.badRequest
            case .unauthorized: throw AppError.invalidRecovery
            case .tooManyRequests: throw AppError.rateLimited
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    func cerrarSesion() async {
        if let refresh = await sesion.refreshToken {
            _ = try? await client.logout(.init(body: .json(.init(refreshToken: refresh))))
        }
        await sesion.borrar()
    }

    // MARK: Perfil, familia y sesiones

    func perfil() async throws -> Perfil {
        do {
            switch try await client.getMe() {
            case .ok(let ok):
                let me = try ok.body.json
                return Perfil(
                    userId: me.userId, email: me.email, nombre: me.displayName, familiaId: me.familyId, familia: me.familyName,
                    miembros: me.members.map { Miembro(id: $0.userId, nombre: $0.displayName, esPropietario: $0.role == .owner, color: $0.color) }
                )
            case .unauthorized: throw AppError.unauthorized
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    func cambiarNombre(_ nombre: String) async throws {
        do {
            switch try await client.updateMe(.init(body: .json(.init(displayName: nombre)))) {
            case .ok: return
            case .badRequest: throw AppError.badRequest
            case .unauthorized: throw AppError.unauthorized
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    func crearInvitacion() async throws -> InvitacionCreada {
        do {
            switch try await client.createInvitation() {
            case .created(let ok):
                let inv = try ok.body.json
                return InvitacionCreada(codigo: inv.code, caduca: inv.expiresAt)
            case .conflict: throw AppError.familyFull
            case .unauthorized: throw AppError.unauthorized
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    func sesiones() async throws -> [SesionActiva] {
        do {
            switch try await client.listSessions() {
            case .ok(let ok):
                return try ok.body.json.map { SesionActiva(id: $0.id, dispositivo: $0.deviceName, ultimoUso: $0.lastUsedAt, esEsta: $0.current) }
            case .unauthorized: throw AppError.unauthorized
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    func cerrarSesion(id: String) async throws {
        do {
            switch try await client.revokeSession(.init(path: .init(id: id))) {
            case .noContent, .notFound: return
            case .unauthorized: throw AppError.unauthorized
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    // MARK: Fotos

    func subirFoto(id: UUID, datos: Data) async throws {
        do {
            switch try await client.uploadFile(.init(path: .init(id: id.uuidString.lowercased()), body: .jpeg(HTTPBody(datos)))) {
            case .noContent: return
            case .unauthorized: throw AppError.unauthorized
            case .forbidden: throw AppError.forbidden
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    func descargarFoto(id: UUID) async throws -> Data {
        do {
            switch try await client.downloadFile(.init(path: .init(id: id.uuidString.lowercased()))) {
            case .ok(let ok): return try await Data(collecting: try ok.body.jpeg, upTo: 8 * 1024 * 1024)
            case .unauthorized: throw AppError.unauthorized
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    // MARK: Comandos

    func confirmarCompra(compraId: UUID, listaId: UUID, tiendaId: UUID?, fecha: Date, totalCents: Int64?, pagoFamiliar: Bool) async throws -> CompraTerminada {
        do {
            let cuerpo = Components.Schemas.ConfirmPurchaseRequest(
                purchaseId: compraId.uuidString.lowercased(), listId: listaId.uuidString.lowercased(), storeId: tiendaId?.uuidString.lowercased(),
                date: DiaCalendario.texto(fecha), totalCents: totalCents, paidScope: pagoFamiliar ? .family : .personal
            )
            switch try await client.confirmPurchase(.init(body: .json(cuerpo))) {
            case .ok(let ok):
                let r = try ok.body.json
                return CompraTerminada(totalCents: r.totalCents, itemCount: r.itemCount)
            case .badRequest: throw AppError.badRequest
            case .forbidden: throw AppError.forbidden
            case .unauthorized: throw AppError.unauthorized
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    func cocinarComida(entradaId: UUID, lineas: [LineaConsumo]) async throws {
        do {
            let consumo: [Components.Schemas.CookMealLine] = lineas.map { l in
                .init(pantryItemId: l.pantryItemId.uuidString.lowercased(), amount: l.esExacto ? max(l.cantidad ?? 0, 0) : nil, level: l.esExacto ? nil : l.nivel.flatMap { .init(rawValue: $0.rawValue) })
            }
            let cuerpo = Components.Schemas.CookMealRequest(entryId: entradaId.uuidString.lowercased(), consumption: consumo)
            switch try await client.cookMeal(.init(body: .json(cuerpo))) {
            case .ok: return
            case .badRequest: throw AppError.badRequest
            case .forbidden: throw AppError.forbidden
            case .unauthorized: throw AppError.unauthorized
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    /// Devuelve cuántos artículos se añadieron o subieron en la lista.
    func generarCompraDelMenu(desde: Date, hasta: Date) async throws -> (cambios: Int, sinEnlace: Int) {
        do {
            let cuerpo = Components.Schemas.GenerateShoppingRequest(from: DiaCalendario.texto(desde), to: DiaCalendario.texto(hasta))
            switch try await client.generateShoppingFromPlan(.init(body: .json(cuerpo))) {
            case .ok(let ok):
                let r = try ok.body.json
                return (r.added + r.updated, r.skipped)
            case .badRequest: throw AppError.badRequest
            case .forbidden: throw AppError.forbidden
            case .unauthorized: throw AppError.unauthorized
            default: throw AppError.server
            }
        } catch { throw AppError.from(error) }
    }

    // MARK: Sync (SyncTransport)

    func push(_ changes: [SyncChangeDTO]) async throws -> PushResultDTO {
        do {
            let cambios: [Components.Schemas.SyncChange] = changes.map { c in
                .init(
                    entity: c.entity, id: c.id.uuidString.lowercased(), op: c.op == .upsert ? .upsert : .delete, baseVersion: c.baseVersion,
                    data: c.data.flatMap(Self.aContenedor)
                )
            }
            switch try await client.syncPush(.init(body: .json(.init(changes: cambios)))) {
            case .ok(let ok):
                let r = try ok.body.json
                return PushResultDTO(
                    applied: r.applied.compactMap { a in UUID(uuidString: a.id).map { AppliedDTO(entity: a.entity, id: $0, version: a.version, serverSeq: a.serverSeq) } },
                    conflicts: r.conflicts.compactMap { Self.registro($0.server) }
                )
            case .forbidden: throw SyncError.forbidden
            case .unauthorized: throw SyncError.unauthorized
            default: throw SyncError.server
            }
        } catch { throw Self.errorDeSync(error) }
    }

    func pull(since: Int64, limit: Int) async throws -> PullResultDTO {
        do {
            switch try await client.syncPull(.init(query: .init(since: since, limit: limit))) {
            case .ok(let ok):
                let r = try ok.body.json
                return PullResultDTO(
                    changes: r.changes.compactMap(Self.registro),
                    activity: r.activity.compactMap { a in UUID(uuidString: a.id).map { ActivityDTO(id: $0, summary: a.summary, createdAt: a.createdAt) } },
                    revoked: r.revoked.compactMap { rv in UUID(uuidString: rv.id).map { RevokedDTO(entity: rv.entity, id: $0) } },
                    next: r.next,
                    hasMore: r.hasMore
                )
            case .unauthorized: throw SyncError.unauthorized
            default: throw SyncError.server
            }
        } catch { throw Self.errorDeSync(error) }
    }

    private static func registro(_ r: Components.Schemas.SyncRecord) -> SyncRecordDTO? {
        guard let id = UUID(uuidString: r.id), let dueño = UUID(uuidString: r.ownerId), let data = deContenedor(r.data) else { return nil }
        return SyncRecordDTO(
            entity: r.entity, id: id, version: r.version, serverSeq: r.serverSeq, ownerId: dueño, createdAt: r.createdAt, updatedAt: r.updatedAt,
            deletedAt: r.deletedAt, data: data
        )
    }

    /// El `data` genérico del contrato (objeto libre) ↔ `JSONObject` de JadeCore, pasando por JSON.
    private static func aContenedor(_ o: JSONObject) -> Components.Schemas.SyncData? {
        guard let datos = try? JSONEncoder().encode(o) else { return nil }
        return try? JSONDecoder().decode(Components.Schemas.SyncData.self, from: datos)
    }

    private static func deContenedor(_ c: Components.Schemas.SyncData) -> JSONObject? {
        guard let datos = try? JSONEncoder().encode(c) else { return nil }
        return try? JSONDecoder().decode(JSONObject.self, from: datos)
    }

    private static func errorDeSync(_ error: any Error) -> SyncError {
        if let s = error as? SyncError { return s }
        switch AppError.from(error) {
        case .offline: return .offline
        case .unauthorized: return .unauthorized
        case .forbidden: return .forbidden
        default: return .server
        }
    }
}
