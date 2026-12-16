import Foundation
import Observation
import UserNotifications

/// Temporizadores del modo cocina. Guardan la hora de fin (no una cuenta atrás), así que siguen bien si la pantalla se apaga
/// o la app pasa a segundo plano; además se programa un aviso local por si no estás mirando.
@MainActor @Observable
final class CookTimers {
    private(set) var fines: [Int: Date] = [:]
    private(set) var terminados: Set<Int> = []
    private var tarea: Task<Void, Never>?

    func segundosRestantes(_ paso: Int, ahora: Date = .now) -> Int? {
        fines[paso].map { max(0, Int($0.timeIntervalSince(ahora).rounded(.up))) }
    }

    func iniciar(paso: Int, segundos: Int, receta: String) {
        fines[paso] = Date().addingTimeInterval(TimeInterval(segundos))
        terminados.remove(paso)
        programarAviso(paso: paso, segundos: segundos)
        vigilar()
    }

    func parar(paso: Int) {
        fines[paso] = nil
        terminados.remove(paso)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.id(paso)])
    }

    func pararTodos() {
        tarea?.cancel()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: fines.keys.map(Self.id))
        fines = [:]; terminados = []
    }

    private static func id(_ paso: Int) -> String { "cocina.temporizador.\(paso)" }

    /// El texto del aviso es genérico a propósito: no revela nada en la pantalla bloqueada.
    private func programarAviso(paso: Int, segundos: Int) {
        Task {
            let centro = UNUserNotificationCenter.current()
            guard (try? await centro.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let c = UNMutableNotificationContent()
            c.title = String(localized: "Temporizador de cocina")
            c.body = String(localized: "Se ha acabado el tiempo. Mira cómo va la cocina.")
            c.sound = .default
            let t = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(max(1, segundos)), repeats: false)
            try? await centro.add(UNNotificationRequest(identifier: Self.id(paso), content: c, trigger: t))
        }
    }

    private func vigilar() {
        guard tarea == nil || tarea?.isCancelled == true else { return }
        tarea = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self else { return }
                let ahora = Date()
                for (paso, fin) in self.fines where fin <= ahora && !self.terminados.contains(paso) { self.terminados.insert(paso) }
                if self.fines.isEmpty { self.tarea = nil; return }
            }
        }
    }
}
