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

/// Bloques de la pantalla de Inicio, que cada persona puede ocultar y reordenar en su iPhone.
enum BloqueInicio: String, CaseIterable, Identifiable {
    case tuDia, menu, finanzas, compra, despensa, tareas, jade, actividad
    var id: String { rawValue }
    var titulo: LocalizedStringKey {
        switch self {
        case .tuDia: "Tu día"
        case .menu: "Menú de hoy"
        case .finanzas: "Mis finanzas"
        case .compra: "Compra"
        case .despensa: "Despensa"
        case .tareas: "Tareas"
        case .jade: "Jade"
        case .actividad: "En casa, últimamente"
        }
    }
    /// Las tarjetas pequeñas se colocan de dos en dos.
    var esTarjeta: Bool { switch self { case .compra, .despensa, .tareas, .jade: true; default: false } }
    /// Módulo que debe estar activo para mostrarlo.
    var modulo: Modulo? {
        switch self { case .finanzas: .finanzas; case .menu: .despensa; case .compra: .compra; case .despensa: .despensa; case .tareas: .tareas; case .jade: .jade; default: nil }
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

    /// Orden de los bloques de Inicio (siempre completo: lo que falte se añade al final).
    var homeOrder: [BloqueInicio] { didSet { defaults.set(homeOrder.map(\.rawValue), forKey: "homeOrder") } }
    var homeHidden: Set<BloqueInicio> { didSet { defaults.set(homeHidden.map(\.rawValue).sorted(), forKey: "homeHidden") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasSeenWelcome = defaults.bool(forKey: "hasSeenWelcome")
        hasChosenModules = defaults.bool(forKey: "hasChosenModules")
        appearance = Apariencia(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .automatico
        hideAmounts = defaults.bool(forKey: "hideAmounts")
        faceIDEnabled = defaults.object(forKey: "faceIDEnabled") as? Bool ?? true
        let orden = ((defaults.array(forKey: "homeOrder") as? [String]) ?? []).compactMap(BloqueInicio.init(rawValue:))
        homeOrder = orden + BloqueInicio.allCases.filter { !orden.contains($0) }
        homeHidden = Set(((defaults.array(forKey: "homeHidden") as? [String]) ?? []).compactMap(BloqueInicio.init(rawValue:)))
        let guardados = (defaults.array(forKey: "activeModules") as? [String]) ?? []
        activeModules = guardados.isEmpty ? Set(Modulo.allCases) : Set(guardados.compactMap(Modulo.init(rawValue:)))
    }

    /// Al cerrar sesión se olvida lo de la cuenta, no la apariencia.
    func resetAccountScoped() {
        hasChosenModules = false
        activeModules = Set(Modulo.allCases)
        homeOrder = BloqueInicio.allCases
        homeHidden = []
    }
}
