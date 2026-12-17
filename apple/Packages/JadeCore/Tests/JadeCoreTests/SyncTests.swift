import Foundation
import SwiftData
import Testing
@testable import JadeCore

/// Servidor simulado: lleva su propia versión de cada registro y un contador `serverSeq`.
private final class ServidorFalso: SyncTransport, @unchecked Sendable {
    private let lock = NSLock()
    var registros: [UUID: SyncRecordDTO] = [:]
    var seq: Int64 = 0
    var pendientesParaPull: [SyncRecordDTO] = []
    var revocados: [RevokedDTO] = []
    var fallo: SyncError?
    var pushes: [[SyncChangeDTO]] = []
    let yo: UUID

    init(yo: UUID) { self.yo = yo }

    func push(_ changes: [SyncChangeDTO]) async throws -> PushResultDTO {
        try lock.withLock {
            if let fallo { throw fallo }
            pushes.append(changes)
            var applied: [AppliedDTO] = [], conflicts: [SyncRecordDTO] = []
            for c in changes {
                let actual = registros[c.id]
                if (actual?.version ?? 0) != c.baseVersion { conflicts.append(actual!); continue }
                seq += 1
                var r = actual ?? SyncRecordDTO(id: c.id, version: 0, serverSeq: 0, ownerId: yo, createdAt: .now, updatedAt: .now, data: c.data ?? [:])
                r.version += 1; r.serverSeq = seq; r.updatedAt = .now
                if c.op == .delete { r.deletedAt = .now } else if let d = c.data { r.data = d }
                registros[c.id] = r
                applied.append(AppliedDTO(id: c.id, version: r.version, serverSeq: seq))
            }
            return PushResultDTO(applied: applied, conflicts: conflicts)
        }
    }

    func pull(since: Int64, limit: Int) async throws -> PullResultDTO {
        try lock.withLock {
            if let fallo { throw fallo }
            let todos = pendientesParaPull.filter { $0.serverSeq > since }.sorted { $0.serverSeq < $1.serverSeq }
            let pagina = Array(todos.prefix(limit))
            let next = pagina.last?.serverSeq ?? since
            return PullResultDTO(changes: pagina, revoked: next >= (todos.last?.serverSeq ?? 0) ? revocados : [], next: next, hasMore: todos.count > pagina.count)
        }
    }
}

@MainActor
private struct Entorno {
    let container: ModelContainer
    let repo: TagsRepository
    let motor: SyncEngine
    let servidor: ServidorFalso
    let yo = UUID.v7()

    init() throws {
        container = try JadeSchema.container(inMemory: true)
        let yo = self.yo
        repo = TagsRepository(context: container.mainContext, currentUserId: yo)
        motor = SyncEngine(modelContainer: container)
        servidor = ServidorFalso(yo: yo)
    }

    func ajeno(_ nombre: String, version: Int = 1, seq: Int64, scope: ScopeKind = .family, id: UUID = .v7(), dueño: UUID = .v7()) -> SyncRecordDTO {
        SyncRecordDTO(id: id, version: version, serverSeq: seq, ownerId: dueño, createdAt: .now, updatedAt: .now, data: ["name": .string(nombre), "color": .string("#fff"), "scope": .string(scope.rawValue)])
    }
    /// El contexto principal recibe lo guardado por el motor (otro contexto) un instante después.
    func sincronizar() async throws -> SyncReport {
        let informe = try await motor.sync(transport: servidor)
        try await Task.sleep(for: .milliseconds(150))
        return informe
    }
    /// Relee un registro como lo haría `@Query` tras una sincronización.
    func fresca(_ id: UUID) throws -> JadeCore.Tag { try etiquetas().first { $0.id == id }! }
    func asentar() async throws { try await Task.sleep(for: .milliseconds(150)) }
    /// Deja un registro tanto en la «base de datos» del servidor como en lo que recibirá el pull.
    func servidorTiene(_ r: SyncRecordDTO) {
        servidor.registros[r.id] = r
        servidor.pendientesParaPull.removeAll { $0.id == r.id }
        servidor.pendientesParaPull.append(r)
    }
    func etiquetas() throws -> [JadeCore.Tag] { try container.mainContext.fetch(FetchDescriptor<JadeCore.Tag>(sortBy: [SortDescriptor(\.name)])) }
}

@MainActor
@Suite("Sincronización", .serialized)
struct SyncTests {
    @Test("Crear guarda en local, encola y, al sincronizar, queda confirmado con versión 1")
    func crear() async throws {
        let e = try Entorno()
        let tag = try e.repo.create(name: "Cocina", color: "#3E8E6B", scope: .family)
        #expect(try e.repo.pendingCount() == 1)
        #expect(tag.pendingSync && tag.version == 0)

        let informe = try await e.sincronizar()
        #expect(informe.pushed == 1)
        #expect(try e.repo.pendingCount() == 0)
        let guardada = try e.etiquetas()[0]
        #expect(guardada.version == 1 && !guardada.pendingSync && guardada.serverSeq == 1)
        #expect(e.servidor.registros[tag.id]?.data["name"]?.stringValue == "Cocina")
    }

    @Test("Varias ediciones antes de enviar se convierten en un solo cambio")
    func colapsa() async throws {
        let e = try Entorno()
        let tag = try e.repo.create(name: "A", color: "#000", scope: .personal)
        try e.repo.update(tag, name: "B", color: "#000", scope: .personal)
        try e.repo.update(tag, name: "C", color: "#000", scope: .personal)
        _ = try await e.sincronizar()
        #expect(e.servidor.pushes.count == 1 && e.servidor.pushes[0].count == 1)
        #expect(e.servidor.registros[tag.id]?.data["name"]?.stringValue == "C")
    }

    @Test("Borrar algo que nunca se envió no deja rastro; borrar algo enviado envía una baja")
    func borrar() async throws {
        let e = try Entorno()
        let local = try e.repo.create(name: "Efímera", color: "#000", scope: .personal)
        try e.repo.delete(local)
        #expect(try e.etiquetas().isEmpty)
        #expect(try e.repo.pendingCount() == 0)

        let enviada = try e.repo.create(name: "Vieja", color: "#000", scope: .family)
        _ = try await e.sincronizar()
        try e.repo.delete(try e.fresca(enviada.id))
        #expect(try e.repo.visible().isEmpty)
        _ = try await e.sincronizar()
        #expect(e.servidor.registros[enviada.id]?.deletedAt != nil)
    }

    @Test("Sin conexión no se pierde nada: el cambio sigue en la bandeja y se envía luego")
    func sinConexion() async throws {
        let e = try Entorno()
        _ = try e.repo.create(name: "Offline", color: "#000", scope: .family)
        e.servidor.fallo = .offline
        await #expect(throws: SyncError.offline) { try await e.motor.sync(transport: e.servidor) }
        #expect(try e.repo.pendingCount() == 1)
        e.servidor.fallo = nil
        let informe = try await e.sincronizar()
        #expect(informe.pushed == 1)
        #expect(try e.repo.pendingCount() == 0)
    }

    @Test("Un 403 del servidor no borra el cambio local ni lo da por enviado")
    func prohibido() async throws {
        let e = try Entorno()
        _ = try e.repo.create(name: "X", color: "#000", scope: .family)
        e.servidor.fallo = .forbidden
        await #expect(throws: SyncError.forbidden) { try await e.motor.sync(transport: e.servidor) }
        #expect(try e.repo.pendingCount() == 1)
    }

    @Test("Recibe lo del otro iPhone y avanza el cursor; sin cambios nuevos no repite")
    func recibir() async throws {
        let e = try Entorno()
        e.servidor.pendientesParaPull = [e.ajeno("De Helena", seq: 5)]
        let primero = try await e.sincronizar()
        #expect(primero.pulled == 1)
        #expect(try e.etiquetas().map(\.name) == ["De Helena"])
        let segundo = try await e.sincronizar()
        #expect(segundo.pulled == 0)
    }

    @Test("Pagina el pull hasta recibirlo todo")
    func paginado() async throws {
        let e = try Entorno()
        e.servidor.pendientesParaPull = (1...450).map { e.ajeno("t\($0)", seq: Int64($0)) }
        let informe = try await e.sincronizar()
        #expect(informe.pulled == 450)
        #expect(try e.etiquetas().count == 450)
    }

    @Test("Revocación: lo que el otro pasa a personal desaparece de este dispositivo, también de la bandeja")
    func revocado() async throws {
        let e = try Entorno()
        let id = UUID.v7()
        e.servidor.pendientesParaPull = [e.ajeno("Compartida", seq: 1, id: id)]
        _ = try await e.sincronizar()
        #expect(try e.etiquetas().count == 1)
        e.servidor.revocados = [RevokedDTO(id: id)]
        e.servidor.pendientesParaPull = [e.ajeno("otra", seq: 2)]
        let informe = try await e.sincronizar()
        #expect(informe.revoked == 1)
        #expect(try e.etiquetas().map(\.name) == ["otra"])
    }

    @Test("Si cambió en los dos sitios no se pisa: queda en conflicto y se ofrece elegir")
    func conflicto() async throws {
        let e = try Entorno()
        let id = UUID.v7()
        e.servidorTiene(e.ajeno("Original", seq: 1, id: id))
        _ = try await e.sincronizar()
        let tag = try e.etiquetas()[0]
        try e.repo.update(tag, name: "Mía", color: "#000", scope: .family)
        e.servidorTiene(e.ajeno("Suya", version: 2, seq: 2, id: id))
        let informe = try await e.sincronizar()
        #expect(informe.conflicts >= 1)
        let tras = try e.fresca(tag.id)
        #expect(tras.name == "Mía")
        #expect(tras.hasConflict)
        #expect(tras.conflictServerCopy?.data["name"]?.stringValue == "Suya")
    }

    @Test("Resolver «La suya» descarta mi cambio; «La mía» lo reenvía sobre la versión del servidor")
    func resolver() async throws {
        let e = try Entorno()
        let id = UUID.v7()
        e.servidorTiene(e.ajeno("Original", seq: 1, id: id, dueño: e.yo))
        _ = try await e.sincronizar()
        let tag = try e.etiquetas()[0]
        try e.repo.update(tag, name: "Mía", color: "#000", scope: .family)
        e.servidorTiene(e.ajeno("Suya", version: 2, seq: 2, id: id, dueño: e.yo))
        _ = try await e.sincronizar()
        #expect(try e.fresca(id).hasConflict)

        try await e.motor.resolveKeepingMine(id); try await e.asentar()
        #expect(try !e.fresca(id).hasConflict)
        #expect(try e.fresca(id).version == 2)
        _ = try await e.sincronizar()
        #expect(e.servidor.registros[id]?.data["name"]?.stringValue == "Mía")
        #expect(e.servidor.registros[id]?.version == 3)

        // Segunda vuelta: ahora elegimos la suya.
        try e.repo.update(try e.fresca(id), name: "Otra mía", color: "#000", scope: .family)
        e.servidorTiene(e.ajeno("Suya 2", version: 4, seq: 9, id: id, dueño: e.yo))
        _ = try await e.sincronizar()
        #expect(try e.fresca(id).hasConflict)
        try await e.motor.resolveUsingTheirs(id); try await e.asentar()
        let final = try e.fresca(id)
        #expect(final.name == "Suya 2")
        #expect(!final.hasConflict)
        #expect(!final.pendingSync)
        #expect(try e.repo.pendingCount() == 0)
    }

    @Test("Solo quien creó el registro puede cambiar su ámbito en local")
    func ambito() async throws {
        let e = try Entorno()
        e.servidor.pendientesParaPull = [e.ajeno("De Helena", seq: 1)]
        _ = try await e.sincronizar()
        let ajena = try e.etiquetas()[0]
        try e.repo.update(ajena, name: "De Helena", color: "#fff", scope: .personal)
        #expect(ajena.scope == .family)
    }

    @Test("Cerrar sesión borra todo del dispositivo")
    func wipe() async throws {
        let e = try Entorno()
        _ = try e.repo.create(name: "A", color: "#000", scope: .personal)
        _ = try await e.sincronizar()
        try await e.motor.wipe(); try await e.asentar()
        #expect(try e.etiquetas().isEmpty)
        #expect(try e.repo.pendingCount() == 0)
    }

    @Test("Los UUID v7 son válidos y ordenables por tiempo")
    func uuid() {
        let a = UUID.v7(now: Date(timeIntervalSince1970: 1_000))
        let b = UUID.v7(now: Date(timeIntervalSince1970: 2_000))
        #expect(a.uuidString.dropFirst(14).first == "7")
        #expect(a.uuidString < b.uuidString)
    }
}

@MainActor
@Suite("Sincronización: app actualizada")
struct CursorTrasActualizarTests {
    @Test("si la versión anterior no conocía algún tipo, se vuelve a traer desde cero una sola vez")
    func repesca() async throws {
        let e = try Entorno(); defer { withExtendedLifetime(e) {} }
        let id = UUID.v7()
        e.servidor.pendientesParaPull = [SyncRecordDTO(id: id, version: 1, serverSeq: 5, ownerId: e.yo, createdAt: .now, updatedAt: .now, data: ["name": .string("Hogar"), "color": .string("#fff"), "scope": .string("family")])]
        // Estado que deja una versión antigua: cursor por delante del registro y sin lista de tipos.
        let ctx = e.container.mainContext
        ctx.insert(SyncState(cursor: 10)); try ctx.save()
        _ = try await e.motor.sync(transport: e.servidor)
        let tras = ModelContext(e.container)
        #expect(try tras.fetchCount(FetchDescriptor<JadeCore.Tag>()) == 1)
        let estado = try #require(try tras.fetch(FetchDescriptor<SyncState>()).first)
        #expect(estado.cursor == 5 && estado.tiposConocidos?.contains("subscriptions") == true)
        // La segunda vez ya no rebobina.
        let informe = try await e.motor.sync(transport: e.servidor)
        #expect(informe.pulled == 0)
    }
}
