import Foundation
import SwiftData

public struct SyncReport: Equatable, Sendable {
    public var pushed = 0
    public var pulled = 0
    public var conflicts = 0
    public var revoked = 0
    public var activity: [ActivityDTO] = []
    public init() {}
}

/// Motor de sincronización: primero envía la bandeja de salida y luego trae los cambios desde el cursor.
///
/// Cada operación usa un `ModelContext` NUEVO: un contexto de larga vida puede conservar copias antiguas de lo que la
/// persona editó en pantalla y, al sincronizar, pisar su cambio.
public actor SyncEngine {
    private static let pushBatch = 200
    private static let pullLimit = 200

    private let container: ModelContainer
    private var running = false

    public init(modelContainer: ModelContainer) { self.container = modelContainer }

    public func sync(transport: any SyncTransport) async throws -> SyncReport {
        // Una sola sincronización a la vez: si ya hay una en marcha, esta no hace nada.
        guard !running else { return SyncReport() }
        running = true
        defer { running = false }
        let modelContext = ModelContext(container)
        var report = SyncReport()
        try await push(transport, modelContext, &report)
        try await pull(transport, modelContext, &report)
        let state = try syncState(modelContext)
        state.lastSyncAt = .now
        try modelContext.save()
        return report
    }

    // MARK: Envío

    private func push(_ transport: any SyncTransport, _ modelContext: ModelContext, _ report: inout SyncReport) async throws {
        while true {
            let entradas = try modelContext.fetch(FetchDescriptor<OutboxEntry>(sortBy: [SortDescriptor(\.createdAt)]))
            // Instantánea: si el usuario edita durante el envío, ese cambio sigue pendiente.
            var lote: [(change: SyncChangeDTO, tagId: UUID, updatedAt: Date)] = []
            for entrada in entradas.prefix(Self.pushBatch) {
                let id = entrada.recordId
                guard let tag = try modelContext.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.id == id })).first else {
                    modelContext.delete(entrada)
                    continue
                }
                if tag.hasConflict { continue } // espera a que la persona elija
                let change: SyncChangeDTO = tag.deletedAt != nil
                    ? SyncChangeDTO(id: tag.id, op: .delete, baseVersion: tag.version, data: nil)
                    : SyncChangeDTO(id: tag.id, op: .upsert, baseVersion: tag.version, data: TagPayload(name: tag.name, color: tag.color, scope: tag.scope))
                lote.append((change, tag.id, tag.updatedAt))
            }
            try modelContext.save()
            guard !lote.isEmpty else { return }

            let resultado: PushResultDTO
            do {
                resultado = try await transport.push(lote.map(\.change))
            } catch {
                for entrada in entradas { entrada.attempts += 1 }
                try? modelContext.save()
                throw error
            }

            for aplicado in resultado.applied {
                let aplicadoId = aplicado.id
                guard let item = lote.first(where: { $0.tagId == aplicadoId }),
                      let tag = try modelContext.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.id == aplicadoId })).first else { continue }
                tag.version = aplicado.version
                tag.serverSeq = aplicado.serverSeq
                if tag.updatedAt <= item.updatedAt {
                    tag.pendingSync = false
                    try quitarDeBandeja(aplicado.id, modelContext)
                }
                report.pushed += 1
            }
            for servidor in resultado.conflicts {
                let servidorId = servidor.id
                if let tag = try modelContext.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.id == servidorId })).first {
                    tag.conflictData = try SyncCoding.encoder.encode(servidor)
                    report.conflicts += 1
                }
            }
            try modelContext.save()
            // Si el lote no avanzó nada (todo en conflicto), no se repite.
            if resultado.applied.isEmpty { return }
            if entradas.count <= Self.pushBatch { return }
        }
    }

    // MARK: Recepción

    private func pull(_ transport: any SyncTransport, _ modelContext: ModelContext, _ report: inout SyncReport) async throws {
        let state = try syncState(modelContext)
        while true {
            let respuesta = try await transport.pull(since: state.cursor, limit: Self.pullLimit)
            for registro in respuesta.changes { try aplicar(registro, modelContext, &report) }
            for id in respuesta.revoked { try olvidar(id, modelContext); report.revoked += 1 }
            report.activity.append(contentsOf: respuesta.activity)
            state.cursor = respuesta.next
            try modelContext.save()
            if !respuesta.hasMore { return }
        }
    }

    private func aplicar(_ r: SyncRecordDTO, _ modelContext: ModelContext, _ report: inout SyncReport) throws {
        let id = r.id
        if let tag = try modelContext.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.id == id })).first {
            if r.version <= tag.version && !tag.hasConflict { return } // ya lo teníamos (eco de mi propio envío)
            if tag.pendingSync && r.version > tag.version {
                // Cambió en los dos sitios: no se pisa nada, se ofrece elegir.
                tag.conflictData = try SyncCoding.encoder.encode(r)
                report.conflicts += 1
            } else {
                copiar(r, en: tag)
            }
        } else {
            let tag = Tag(id: r.id, ownerId: r.ownerId, scope: r.data.scope, name: r.data.name, color: r.data.color, now: r.createdAt)
            copiar(r, en: tag)
            modelContext.insert(tag)
        }
        report.pulled += 1
    }

    private func copiar(_ r: SyncRecordDTO, en tag: Tag) {
        tag.ownerId = r.ownerId
        tag.scope = r.data.scope
        tag.name = r.data.name
        tag.color = r.data.color
        tag.version = r.version
        tag.serverSeq = r.serverSeq
        tag.createdAt = r.createdAt
        tag.updatedAt = r.updatedAt
        tag.deletedAt = r.deletedAt
        tag.pendingSync = false
        tag.conflictData = nil
    }

    /// El servidor dejó de compartirlo conmigo (familiar → personal del otro): se borra de este dispositivo.
    private func olvidar(_ id: UUID, _ modelContext: ModelContext) throws {
        for tag in try modelContext.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.id == id })) { modelContext.delete(tag) }
        try quitarDeBandeja(id, modelContext)
    }

    private func quitarDeBandeja(_ id: UUID, _ modelContext: ModelContext) throws {
        for e in try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.recordId == id })) { modelContext.delete(e) }
    }

    private func syncState(_ modelContext: ModelContext) throws -> SyncState {
        if let s = try modelContext.fetch(FetchDescriptor<SyncState>()).first { return s }
        let s = SyncState()
        modelContext.insert(s)
        return s
    }

    // MARK: Conflictos

    /// «Quedarme con la mía»: se reenvía sobre la versión del servidor.
    public func resolveKeepingMine(_ id: UUID) throws {
        let modelContext = ModelContext(container)
        guard let tag = try modelContext.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.id == id })).first,
              let servidor = tag.conflictServerCopy else { return }
        tag.version = servidor.version
        tag.serverSeq = servidor.serverSeq
        tag.conflictData = nil
        tag.pendingSync = true
        tag.updatedAt = .now
        if try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.recordId == id })).isEmpty {
            modelContext.insert(OutboxEntry(recordId: id))
        }
        try modelContext.save()
    }

    /// «Usar la otra»: se descarta mi cambio.
    public func resolveUsingTheirs(_ id: UUID) throws {
        let modelContext = ModelContext(container)
        guard let tag = try modelContext.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.id == id })).first,
              let servidor = tag.conflictServerCopy else { return }
        copiar(servidor, en: tag)
        try quitarDeBandeja(id, modelContext)
        try modelContext.save()
    }

    /// Al cerrar sesión: no queda ningún dato de la cuenta en el dispositivo.
    public func wipe() throws {
        let modelContext = ModelContext(container)
        try modelContext.delete(model: Tag.self)
        try modelContext.delete(model: OutboxEntry.self)
        try modelContext.delete(model: SyncState.self)
        try modelContext.save()
    }
}
