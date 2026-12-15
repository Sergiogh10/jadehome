import Foundation
import SwiftData

/// Las vistas nunca escriben en SwiftData: pasan por aquí, que guarda y encola el cambio en la bandeja de salida.
@MainActor
public final class TagsRepository {
    private let context: ModelContext
    private let currentUserId: UUID
    private let now: @Sendable () -> Date

    public init(context: ModelContext, currentUserId: UUID, now: @escaping @Sendable () -> Date = { .now }) {
        self.context = context
        self.currentUserId = currentUserId
        self.now = now
    }

    @discardableResult
    public func create(name: String, color: String, scope: ScopeKind) throws -> Tag {
        let tag = Tag(ownerId: currentUserId, scope: scope, name: name, color: color, now: now())
        context.insert(tag)
        try enqueue(tag.id)
        try context.save()
        return tag
    }

    public func update(_ tag: Tag, name: String, color: String, scope: ScopeKind) throws {
        // Solo la persona propietaria cambia el ámbito (el servidor también lo exige).
        let ambito = tag.ownerId == currentUserId ? scope : tag.scope
        tag.name = name
        tag.color = color
        tag.scope = ambito
        tag.updatedAt = now()
        tag.pendingSync = true
        try enqueue(tag.id)
        try context.save()
    }

    public func delete(_ tag: Tag) throws {
        if tag.version == 0 {
            // Nunca llegó al servidor: se olvida sin dejar rastro.
            try dequeue(tag.id)
            context.delete(tag)
        } else {
            tag.deletedAt = now()
            tag.updatedAt = now()
            tag.pendingSync = true
            try enqueue(tag.id)
        }
        try context.save()
    }

    public func visible() throws -> [Tag] {
        try context.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.name)]))
    }

    public func pendingCount() throws -> Int { try context.fetchCount(FetchDescriptor<OutboxEntry>()) }

    private func enqueue(_ id: UUID) throws {
        let existentes = try context.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.recordId == id }))
        if existentes.isEmpty { context.insert(OutboxEntry(recordId: id, createdAt: now())) }
    }

    private func dequeue(_ id: UUID) throws {
        for e in try context.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.recordId == id })) { context.delete(e) }
    }
}
