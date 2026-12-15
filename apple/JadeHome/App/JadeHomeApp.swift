import SwiftUI
import UserNotifications

@main
struct JadeHomeApp: App {
    // `delegate` es una referencia débil: el presentador debe vivir todo el proceso.
    private static let presenter = NotificationPresenter()

    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UNUserNotificationCenter.current().delegate = Self.presenter
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .modelContainer(model.container)
                .preferredColorScheme(model.ajustes.appearance.esquema)
                .task { await model.arrancar() }
                .onChange(of: scenePhase) { _, nueva in
                    switch nueva {
                    case .active: model.bloqueo.didBecomeActive(); model.vueltaAPrimerPlano()
                    case .inactive: model.bloqueo.didBecomeInactive()
                    case .background: model.bloqueo.didEnterBackground()
                    @unknown default: break
                    }
                }
        }
    }
}
