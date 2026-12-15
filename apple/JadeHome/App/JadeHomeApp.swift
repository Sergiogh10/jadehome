import SwiftUI
import UserNotifications

@main
struct JadeHomeApp: App {
    // `delegate` es una referencia débil: el presentador debe vivir todo el proceso.
    private static let presenter = NotificationPresenter()

    init() {
        UNUserNotificationCenter.current().delegate = Self.presenter
    }

    var body: some Scene {
        WindowGroup {
            HolaJadeView()
        }
    }
}
