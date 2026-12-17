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
            var lote: [(change: SyncChangeDTO, updatedAt: Date)] = []
            for entrada in entradas.prefix(Self.pushBatch) {
                // Una entidad que esta versión de la app no conoce se descarta de la bandeja.
                guard let handler = SyncRegistry.handlers[entrada.entityName] else { modelContext.delete(entrada); continue }
                switch try handler.pendiente(id: entrada.recordId, modelContext) {
                case .huerfano: modelContext.delete(entrada)
                case .enConflicto: continue // espera a que la persona elija
                case .cambio(let cambio, let updatedAt): lote.append((cambio, updatedAt))
                }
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
                guard let handler = SyncRegistry.handlers[aplicado.entity],
                      let item = lote.first(where: { $0.change.id == aplicado.id && $0.change.entity == aplicado.entity }) else { continue }
                switch try handler.confirmar(aplicado, enviado: item.updatedAt, modelContext) {
                case .ausente: continue
                case .listo: try quitarDeBandeja(aplicado.id, modelContext); report.pushed += 1
                case .editadoDespues: report.pushed += 1
                }
            }
            for servidor in resultado.conflicts {
                guard let handler = SyncRegistry.handlers[servidor.entity] else { continue }
                try handler.marcarConflicto(servidor, modelContext)
                report.conflicts += 1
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
        // Una versión anterior de la app pudo pasar de largo tipos que no conocía (el cursor avanzó igual).
        // Si ahora se conocen otros, se vuelve a traer todo desde el principio: lo que ya está se ignora por su versión.
        let tipos = SyncRegistry.handlers.keys.sorted().joined(separator: ",")
        if state.tiposConocidos != tipos {
            state.cursor = 0
            state.tiposConocidos = tipos
        }
        while true {
            let respuesta = try await transport.pull(since: state.cursor, limit: Self.pullLimit)
            for registro in respuesta.changes {
                // Una entidad que esta versión no conoce se ignora (el cursor sigue avanzando).
                guard let handler = SyncRegistry.handlers[registro.entity] else { continue }
                try handler.aplicar(registro, modelContext, &report)
            }
            for r in respuesta.revoked {
                try SyncRegistry.handlers[r.entity]?.olvidar(id: r.id, modelContext)
                try quitarDeBandeja(r.id, modelContext)
                report.revoked += 1
            }
            report.activity.append(contentsOf: respuesta.activity)
            state.cursor = respuesta.next
            try modelContext.save()
            if !respuesta.hasMore { return }
        }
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
        for (nombre, handler) in SyncRegistry.handlers where try handler.mantenerLaMia(id: id, modelContext) {
            if try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.recordId == id })).isEmpty {
                modelContext.insert(OutboxEntry(recordId: id, entity: nombre))
            }
            try modelContext.save()
            return
        }
    }

    /// «Usar la otra»: se descarta mi cambio.
    public func resolveUsingTheirs(_ id: UUID) throws {
        let modelContext = ModelContext(container)
        for handler in SyncRegistry.handlers.values where try handler.usarLaOtra(id: id, modelContext) {
            try quitarDeBandeja(id, modelContext)
            try modelContext.save()
            return
        }
    }

    /// Al cerrar sesión: no queda ningún dato de la cuenta en el dispositivo.
    public func wipe() throws {
        let modelContext = ModelContext(container)
        for handler in SyncRegistry.handlers.values { try handler.borrarTodo(modelContext) }
        try modelContext.delete(model: ActivityEntry.self)
        try modelContext.delete(model: OutboxEntry.self)
        try modelContext.delete(model: SyncState.self)
        try modelContext.save()
    }
}
