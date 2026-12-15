import UserNotifications

enum LocalNotifications {
    enum Resultado: Sendable, Equatable {
        case programada(Date)
        case permisoDenegado
        case error
    }

    /// Programa una notificación local para dentro de `segundos` (por defecto, 1 minuto).
    static func programarPrueba(en segundos: TimeInterval = 60) async -> Resultado {
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                return .permisoDenegado
            }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Hola, Jade")
            content.body = String(localized: "Esta notificación local se programó hace un minuto.")
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: segundos, repeats: false)
            let request = UNNotificationRequest(identifier: "fase0.prueba", content: content, trigger: trigger)
            try await center.add(request)
            return .programada(Date().addingTimeInterval(segundos))
        } catch {
            return .error
        }
    }
}

/// Permite ver el aviso también con la app en primer plano (útil en el simulador).
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
