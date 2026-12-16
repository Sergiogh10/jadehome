import Foundation
import SwiftData
import Testing
@testable import JadeCore

@MainActor
@Suite("Centro de actividad", .serialized)
struct ActividadTests {
    private func dto(_ texto: String, hace s: TimeInterval, id: UUID = .v7()) -> ActivityDTO {
        ActivityDTO(id: id, summary: texto, createdAt: Date.now.addingTimeInterval(-s))
    }

    @Test("Guarda lo nuevo y no duplica lo que ya estaba")
    func sinDuplicados() throws {
        let contenedor = try JadeSchema.container(inMemory: true) // se conserva: el contexto no retiene el contenedor
        let c = contenedor.mainContext
        let a = dto("Helena ha creado la tarea «Colada»", hace: 60)
        try ActivityStore.guardar([a], en: c)
        try ActivityStore.guardar([a, dto("Sergio ha completado la tarea «Colada»", hace: 5)], en: c)
        #expect(try c.fetchCount(FetchDescriptor<ActivityEntry>()) == 2)
    }

    @Test("Conserva solo las más recientes cuando se pasa del límite")
    func limite() throws {
        let contenedor = try JadeSchema.container(inMemory: true) // se conserva: el contexto no retiene el contenedor
        let c = contenedor.mainContext
        try ActivityStore.guardar((0..<8).map { dto("evento \($0)", hace: Double($0) * 10) }, en: c, limite: 5)
        let quedan = try c.fetch(FetchDescriptor<ActivityEntry>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
        #expect(quedan.map(\.summary) == ["evento 0", "evento 1", "evento 2", "evento 3", "evento 4"])
    }

    @Test("Guardar una lista vacía no toca nada")
    func vacia() throws {
        let contenedor = try JadeSchema.container(inMemory: true) // se conserva: el contexto no retiene el contenedor
        let c = contenedor.mainContext
        try ActivityStore.guardar([], en: c)
        #expect(try c.fetchCount(FetchDescriptor<ActivityEntry>()) == 0)
    }
}
