import Foundation
import Testing
@testable import JadeCore

private actor CentroFalso: LocalNotificationScheduling {
    var programadas: [String: ReminderItem] = [:]
    func pendingIdentifiers() async -> Set<String> { Set(programadas.keys) }
    func schedule(_ item: ReminderItem) async throws { programadas[item.id] = item }
    func remove(ids: [String]) async { for id in ids { programadas[id] = nil } }
    func ids() -> Set<String> { Set(programadas.keys) }
}

@Suite("Recordatorios locales")
struct ReminderSchedulerTests {
    let ahora = Date(timeIntervalSince1970: 1_000_000)

    private func items(_ n: Int, desde: TimeInterval = 60) -> [ReminderItem] {
        (0..<n).map { ReminderItem(id: "r\($0)", fireDate: ahora.addingTimeInterval(desde + Double($0) * 60), title: "t", body: "b") }
    }

    @Test("Programa como mucho 60 y elige las más próximas")
    func ventana() async throws {
        let centro = CentroFalso()
        try await ReminderScheduler(center: centro).reconcile(items(100).shuffled(), now: ahora)
        let ids = await centro.ids()
        #expect(ids.count == 60)
        #expect(ids.contains("r0") && ids.contains("r59") && !ids.contains("r60"))
    }

    @Test("Quita las que ya no existen y no programa las pasadas")
    func limpieza() async throws {
        let centro = CentroFalso()
        let s = ReminderScheduler(center: centro)
        try await s.reconcile(items(5), now: ahora)
        try await s.reconcile(Array(items(5).dropFirst(2)) + [ReminderItem(id: "vieja", fireDate: ahora.addingTimeInterval(-5), title: "", body: "")], now: ahora)
        #expect(await centro.ids() == ["r2", "r3", "r4"])
    }
}
