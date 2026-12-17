import Foundation
import JadeCore
import SwiftData
import UserNotifications

/// Puente con las notificaciones de iOS. Solo ve (y solo quita) los avisos de suscripciones:
/// los temporizadores de cocina y lo demás no se tocan.
struct CentroAvisosSuscripciones: LocalNotificationScheduling {
    func pendingIdentifiers() async -> Set<String> {
        let pendientes = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return Set(pendientes.map(\.identifier).filter { $0.hasPrefix(Suscripciones.prefijoAviso) })
    }

    func schedule(_ item: ReminderItem) async throws {
        let c = UNMutableNotificationContent()
        c.title = item.title
        c.body = item.body
        c.sound = .default
        let partes = Calendar.jade.dateComponents([.year, .month, .day, .hour, .minute], from: item.fireDate)
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: partes, repeats: false)))
    }

    func remove(ids: [String]) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }
}

extension AppModel {
    /// Deja programados los avisos de renovación según lo que hay en este iPhone. No pide permiso: eso se hace al crear una suscripción.
    func reprogramarAvisos() async {
        let subs = (try? container.mainContext.fetch(FetchDescriptor<Subscription>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
        // Texto genérico a propósito: en la pantalla bloqueada no sale ni el nombre ni el importe (docs/PRIVACY.md).
        let avisos = Suscripciones.recordatorios(subs, titulo: String(localized: "JadeHome"), cuerpo: String(localized: "Tienes una renovación próxima. Ábrela para verla."))
        try? await ReminderScheduler(center: CentroAvisosSuscripciones()).reconcile(avisos)
    }

    func quitarAvisos() async {
        let centro = CentroAvisosSuscripciones()
        await centro.remove(ids: Array(await centro.pendingIdentifiers()))
    }

    func pedirPermisoAvisos() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await reprogramarAvisos()
    }
}
