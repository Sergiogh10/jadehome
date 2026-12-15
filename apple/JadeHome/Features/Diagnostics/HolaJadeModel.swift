import Foundation
import Observation

/// Resultado de una prueba, con texto y si fue bien (el color nunca va solo: siempre icono + texto).
struct PruebaEstado: Equatable {
    enum Tipo { case ninguna, cargando, ok, aviso, error }
    var tipo: Tipo = .ninguna
    var texto: String = ""
}

@MainActor
@Observable
final class HolaJadeModel {
    var pulsaciones = 0
    var health = PruebaEstado()
    var notificacion = PruebaEstado()
    var biometria = PruebaEstado()
    var appGroup = PruebaEstado()

    private let client = HealthClient(config: .current)

    var apiHost: String {
        let url = AppConfig.current.apiBaseURL
        let host = url.host(percentEncoded: false) ?? ""
        return url.port.map { "\(host):\($0)" } ?? host
    }

    func llamarHealth() async {
        health = PruebaEstado(tipo: .cargando, texto: String(localized: "Llamando…"))
        do {
            let r = try await client.fetch()
            let db = r.db.map { " · MySQL: \($0)" } ?? " · sin clave de cliente (sin estado de MySQL)"
            health = PruebaEstado(tipo: .ok, texto: "status: \(r.status)\(db)")
        } catch HealthError.httpStatus(let code) {
            health = PruebaEstado(tipo: .error, texto: String(localized: "El servidor respondió \(code).") )
        } catch HealthError.sinConexion {
            health = PruebaEstado(tipo: .error, texto: String(localized: "Sin conexión con el servidor."))
        } catch {
            health = PruebaEstado(tipo: .error, texto: String(localized: "Respuesta no válida."))
        }
    }

    func programarNotificacion() async {
        notificacion = PruebaEstado(tipo: .cargando, texto: String(localized: "Programando…"))
        switch await LocalNotifications.programarPrueba() {
        case .programada(let fecha):
            let hora = fecha.formatted(.dateTime.hour().minute().second().locale(Locale(identifier: "es_ES")))
            notificacion = PruebaEstado(tipo: .ok, texto: String(localized: "Llegará a las \(hora). Cierra la app para probarlo."))
        case .permisoDenegado:
            notificacion = PruebaEstado(tipo: .aviso, texto: String(localized: "Permiso denegado. Actívalo en Ajustes."))
        case .error:
            notificacion = PruebaEstado(tipo: .error, texto: String(localized: "No se pudo programar."))
        }
    }

    func probarFaceID() async {
        biometria = PruebaEstado(tipo: .cargando, texto: String(localized: "Esperando Face ID…"))
        switch await BiometricAuth.autenticar(motivo: String(localized: "Comprobar que Face ID funciona en JadeHome")) {
        case .correcto: biometria = PruebaEstado(tipo: .ok, texto: String(localized: "Face ID correcto."))
        case .cancelado: biometria = PruebaEstado(tipo: .aviso, texto: String(localized: "Cancelado."))
        case .noDisponible: biometria = PruebaEstado(tipo: .error, texto: String(localized: "Face ID no está disponible o no está configurado."))
        case .fallido: biometria = PruebaEstado(tipo: .error, texto: String(localized: "Face ID no te ha reconocido."))
        }
    }

    func probarAppGroup() {
        guard JadeAppGroup.isAvailable else {
            appGroup = PruebaEstado(tipo: .error, texto: String(localized: "App Group no disponible con esta firma."))
            return
        }
        let marca = Date().formatted(.dateTime.hour().minute().second().locale(Locale(identifier: "es_ES")))
        if JadeAppGroup.write(marca), JadeAppGroup.read() == marca {
            appGroup = PruebaEstado(tipo: .ok, texto: String(localized: "Escrito y leído (\(marca)). Mira el widget y la Share Extension."))
        } else {
            appGroup = PruebaEstado(tipo: .error, texto: String(localized: "El contenedor existe pero no se pudo escribir."))
        }
    }
}
