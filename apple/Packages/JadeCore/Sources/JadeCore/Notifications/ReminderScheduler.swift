import Foundation

public struct ReminderItem: Equatable, Sendable {
    public var id: String
    public var fireDate: Date
    public var title: String
    public var body: String
    public init(id: String, fireDate: Date, title: String, body: String) { self.id = id; self.fireDate = fireDate; self.title = title; self.body = body }
}

public protocol LocalNotificationScheduling: Sendable {
    func pendingIdentifiers() async -> Set<String>
    func schedule(_ item: ReminderItem) async throws
    func remove(ids: [String]) async
}

/// iOS solo conserva 64 notificaciones locales: se programan las 60 más próximas y se rehacen al abrir la app.
public struct ReminderScheduler: Sendable {
    public static let window = 60
    private let center: any LocalNotificationScheduling

    public init(center: any LocalNotificationScheduling) { self.center = center }

    /// Deja programadas exactamente las próximas `window` (futuras), quitando las que ya no valen.
    public func reconcile(_ reminders: [ReminderItem], now: Date = .now) async throws {
        let objetivo = reminders
            .filter { $0.fireDate > now }
            .sorted { $0.fireDate < $1.fireDate }
            .prefix(Self.window)
        let ids = Set(objetivo.map(\.id))
        let pendientes = await center.pendingIdentifiers()
        await center.remove(ids: Array(pendientes.subtracting(ids)))
        for item in objetivo where !pendientes.contains(item.id) { try await center.schedule(item) }
    }
}
