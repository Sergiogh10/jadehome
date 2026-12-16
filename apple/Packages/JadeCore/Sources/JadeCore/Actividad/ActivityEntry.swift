import Foundation
import SwiftData

/// Copia local del centro de actividad familiar. No se sincroniza ni se escribe desde la app:
/// solo guarda lo que el servidor devuelve en cada pull (que ya viene filtrado: nunca hay nada personal ni regalos secretos).
@Model
public final class ActivityEntry {
    @Attribute(.unique) public var id: UUID
    public var summary: String
    public var createdAt: Date

    public init(id: UUID, summary: String, createdAt: Date) {
        self.id = id; self.summary = summary; self.createdAt = createdAt
    }
}

public enum ActivityStore {
    /// Guarda las novedades sin duplicar y conserva solo las `limite` más recientes.
    @MainActor
    public static func guardar(_ nuevas: [ActivityDTO], en context: ModelContext, limite: Int = 200) throws {
        guard !nuevas.isEmpty else { return }
        let existentes = Set(try context.fetch(FetchDescriptor<ActivityEntry>()).map(\.id))
        for a in nuevas where !existentes.contains(a.id) { context.insert(ActivityEntry(id: a.id, summary: a.summary, createdAt: a.createdAt)) }
        try context.save()
        var todas = FetchDescriptor<ActivityEntry>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        todas.fetchOffset = limite
        for sobrante in try context.fetch(todas) { context.delete(sobrante) }
        try context.save()
    }
}
