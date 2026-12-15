import Observation
import SwiftUI

enum Apariencia: String, CaseIterable, Identifiable {
    case claro, oscuro, automatico
    var id: String { rawValue }
    var titulo: LocalizedStringKey {
        switch self { case .claro: "Claro"; case .oscuro: "Oscuro"; case .automatico: "Automático" }
    }
    var esquema: ColorScheme? {
        switch self { case .claro: .light; case .oscuro: .dark; case .automatico: nil }
    }
}

/// Módulos que se pueden activar. En la Fase 1 solo se elige cuáles; cada uno llega en su fase.
enum Modulo: String, CaseIterable, Identifiable {
    case recordatorios, tareas, compra, despensa, finanzas, casa, jade, viajes, regalos, notas
    var id: String { rawValue }
    var titulo: LocalizedStringKey {
        switch self {
        case .recordatorios: "Recordatorios"
        case .tareas: "Tareas"
        case .compra: "Lista de la compra"
        case .despensa: "Despensa y recetas"
        case .finanzas: "Finanzas"
        case .casa: "Casa y mantenimiento"
        case .jade: "Jade, la gata"
        case .viajes: "Viajes"
        case .regalos: "Regalos y deseos"
        case .notas: "Notas y documentos"
        }
    }
    var simbolo: String {
        switch self {
        case .recordatorios: "bell"
        case .tareas: "checklist"
        case .compra: "cart"
        case .despensa: "fork.knife"
        case .finanzas: "eurosign.circle"
        case .casa: "house"
        case .jade: "cat"
        case .viajes: "airplane"
        case .regalos: "gift"
        case .notas: "doc.text"
        }
    }
}

/// Preferencias de este iPhone. Nada sensible: los secretos viven en el Llavero.
@MainActor @Observable
final class AppSettings {
    private let defaults: UserDefaults

    var hasSeenWelcome: Bool { didSet { defaults.set(hasSeenWelcome, forKey: "hasSeenWelcome") } }
    var hasChosenModules: Bool { didSet { defaults.set(hasChosenModules, forKey: "hasChosenModules") } }
    var appearance: Apariencia { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    var hideAmounts: Bool { didSet { defaults.set(hideAmounts, forKey: "hideAmounts") } }
    var faceIDEnabled: Bool { didSet { defaults.set(faceIDEnabled, forKey: "faceIDEnabled") } }
    var activeModules: Set<Modulo> {
        didSet { defaults.set(activeModules.map(\.rawValue).sorted(), forKey: "activeModules") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasSeenWelcome = defaults.bool(forKey: "hasSeenWelcome")
        hasChosenModules = defaults.bool(forKey: "hasChosenModules")
        appearance = Apariencia(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .automatico
        hideAmounts = defaults.bool(forKey: "hideAmounts")
        faceIDEnabled = defaults.object(forKey: "faceIDEnabled") as? Bool ?? true
        let guardados = (defaults.array(forKey: "activeModules") as? [String]) ?? []
        activeModules = guardados.isEmpty ? Set(Modulo.allCases) : Set(guardados.compactMap(Modulo.init(rawValue:)))
    }

    /// Al cerrar sesión se olvida lo de la cuenta, no la apariencia.
    func resetAccountScoped() {
        hasChosenModules = false
        activeModules = Set(Modulo.allCases)
    }
}
