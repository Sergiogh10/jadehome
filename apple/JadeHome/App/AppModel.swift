import Foundation
import JadeCore
import Network
import Observation
import SwiftData
import SwiftUI

/// Estado global de la app: sesión, perfil, sincronización y bloqueo.
@MainActor @Observable
final class AppModel {
    enum Fase: Equatable {
        case arrancando
        case bienvenida
        case sinSesion
        /// Se acaba de crear la cuenta: el código de recuperación se muestra una sola vez.
        case codigoRecuperacion(String)
        case elegirModulos
        case lista
    }

    private(set) var fase: Fase = .arrancando
    /// Se guarda en el iPhone para saber quién es cada uno también al abrir sin conexión; se borra al cerrar sesión.
    private(set) var perfil: Perfil? = (UserDefaults.standard.data(forKey: "jh.perfil")).flatMap { try? JSONDecoder().decode(Perfil.self, from: $0) } {
        didSet {
            if let perfil, let datos = try? JSONEncoder().encode(perfil) { UserDefaults.standard.set(datos, forKey: "jh.perfil") }
            else { UserDefaults.standard.removeObject(forKey: "jh.perfil") }
        }
    }
    private(set) var sinConexion = false
    private(set) var sincronizando = false
    private(set) var pendientes = 0
    private(set) var ultimoError: AppError?

    let ajustes: AppSettings
    let bloqueo: AppLock
    let container: ModelContainer
    let api: APIGateway
    private let sesion: SessionManager
    private let motor: SyncEngine
    private let monitor = NWPathMonitor()
    private var bucle: Task<Void, Never>?

    init() {
        let config = AppConfig.current
        let ajustes = AppSettings()
        self.ajustes = ajustes
        self.bloqueo = AppLock(isEnabled: ajustes.faceIDEnabled)
        // Si el almacén local no se puede abrir, mejor parar que trabajar sobre datos a medias.
        self.container = (try? JadeSchema.container()) ?? { fatalError("No se pudo abrir la base de datos local") }()
        let store = SessionStore(store: KeychainSecretStore())
        self.sesion = SessionManager(store: store, config: config)
        self.api = APIGateway(config: config, sesion: sesion)
        self.motor = SyncEngine(modelContainer: container)
        Task { [weak self] in
            await self?.sesion.alPerderLaSesion { [weak self] in await self?.sesionPerdida() }
        }
        monitor.pathUpdateHandler = { [weak self] path in
            let hayRed = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                self.sinConexion = !hayRed
                if hayRed, self.fase == .lista { self.pedirSync() }
            }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    // MARK: Arranque

    func arrancar() async {
        #if DEBUG
        // Solo en compilaciones de depuración: entrada automática con una cuenta de prueba LOCAL (variables de entorno
        // del proceso). No existe en Release.
        if !(await sesion.haySesion),
           let email = ProcessInfo.processInfo.environment["JH_TEST_EMAIL"],
           let password = ProcessInfo.processInfo.environment["JH_TEST_PASSWORD"] {
            ajustes.hasSeenWelcome = true
            ajustes.hasChosenModules = ProcessInfo.processInfo.environment["JH_TEST_MODULES"] == "1"
            try? await api.login(email: email, password: password)
        }
        if ProcessInfo.processInfo.environment["JH_TEST_EMAIL"] != nil {
            bloqueo.isEnabled = false // el simulador no tiene Face ID
            bloqueo.markUnlocked()
        }
        #endif
        if await sesion.haySesion {
            do {
                perfil = try await api.perfil()
                fase = ajustes.hasChosenModules ? .lista : .elegirModulos
                empezarBucle()
            } catch let error as AppError where error == .unauthorized {
                fase = .sinSesion
            } catch {
                // Sin red al abrir: se entra igual con lo que hay en el iPhone.
                fase = ajustes.hasChosenModules ? .lista : .elegirModulos
                sinConexion = true
                empezarBucle()
            }
        } else {
            fase = ajustes.hasSeenWelcome ? .sinSesion : .bienvenida
        }
    }

    func terminarBienvenida() {
        ajustes.hasSeenWelcome = true
        fase = .sinSesion
    }

    // MARK: Cuenta

    func iniciarSesion(email: String, password: String) async throws {
        try await api.login(email: email, password: password)
        try await entrar()
    }

    func aceptarInvitacion(codigo: String, email: String, password: String, nombre: String) async throws {
        let cuenta = try await api.aceptarInvitacion(codigo: codigo, email: email, password: password, nombre: nombre)
        perfil = try? await api.perfil()
        fase = .codigoRecuperacion(cuenta.codigoRecuperacion)
    }

    func recuperar(email: String, codigo: String, nuevaPassword: String) async throws {
        let cuenta = try await api.recuperar(email: email, codigo: codigo, nuevaPassword: nuevaPassword)
        fase = .codigoRecuperacion(cuenta.codigoRecuperacion)
    }

    /// La persona ya guardó el código de recuperación.
    func codigoGuardado() async {
        bloqueo.markUnlocked()
        if perfil == nil { perfil = try? await api.perfil() }
        fase = ajustes.hasChosenModules ? .lista : .elegirModulos
        empezarBucle()
    }

    func modulosElegidos() {
        ajustes.hasChosenModules = true
        fase = .lista
        empezarBucle()
    }

    private func entrar() async throws {
        perfil = try await api.perfil()
        bloqueo.markUnlocked()
        fase = ajustes.hasChosenModules ? .lista : .elegirModulos
        if fase == .lista { empezarBucle() }
    }

    func cambiarNombre(_ nombre: String) async throws {
        try await api.cambiarNombre(nombre)
        perfil = try await api.perfil()
    }

    func cerrarSesion() async {
        bucle?.cancel()
        await api.cerrarSesion()
        await olvidarDatosLocales()
    }

    /// El servidor ya no reconoce la sesión (la cerraron desde otro iPhone).
    private func sesionPerdida() async {
        bucle?.cancel()
        await olvidarDatosLocales()
    }

    private func olvidarDatosLocales() async {
        await quitarAvisos()
        try? await motor.wipe()
        FotosLocales().borrarTodo()
        ajustes.resetAccountScoped()
        perfil = nil
        pendientes = 0
        bloqueo.reset()
        fase = .sinSesion
    }

    // MARK: Sincronización

    func pedirSync() { Task { await sincronizar() } }

    func sincronizar() async {
        guard fase == .lista, !sincronizando else { return }
        sincronizando = true
        defer { sincronizando = false }
        // Primero las fotos, para que al llegar su registro a la otra persona ya estén en el servidor.
        let puerta = api
        await FotosLocales().subirPendientes { id, datos in try await puerta.subirFoto(id: id, datos: datos) }
        do {
            let informe = try await motor.sync(transport: api)
            sinConexion = false
            ultimoError = nil
            try? ActivityStore.guardar(informe.activity, en: container.mainContext)
        } catch {
            let app = AppError.from(error)
            if app == .offline { sinConexion = true } else { ultimoError = app }
        }
        actualizarPendientes()
        await reprogramarAvisos()
    }

    /// `confirm_purchase`: el servidor decide con lo que ya tiene, así que primero se envía lo marcado en este iPhone.
    func terminarCompra(lista: ShoppingList, tienda: Store?, totalCents: Int64? = nil, pagoFamiliar: Bool = true) async throws -> CompraTerminada {
        while sincronizando { try? await Task.sleep(for: .milliseconds(100)) }
        await sincronizar()
        if sinConexion { throw AppError.offline }
        if ultimoError != nil || pendientes > 0 { throw AppError.server }
        let r = try await api.confirmarCompra(
            compraId: UUID.v7(), listaId: lista.id, tiendaId: tienda?.id, fecha: .now, totalCents: totalCents, pagoFamiliar: pagoFamiliar
        )
        await sincronizar() // trae la despensa, la compra y la lista ya vaciada
        return r
    }

    /// Comandos de cocina: como `confirm_purchase`, primero se envía lo pendiente de este iPhone para que el servidor decida con lo último.
    private func prepararComando() async throws {
        while sincronizando { try? await Task.sleep(for: .milliseconds(100)) }
        await sincronizar()
        if sinConexion { throw AppError.offline }
        if ultimoError != nil || pendientes > 0 { throw AppError.server }
    }

    /// `cook_meal`: marca la comida y descuenta de la despensa las cantidades que la persona ha confirmado.
    func cocinar(_ entrada: MealPlanEntry, lineas: [LineaConsumo]) async throws {
        try await prepararComando()
        try await api.cocinarComida(entradaId: entrada.id, lineas: lineas)
        await sincronizar()
    }

    /// `generate_shopping_from_plan` para una semana. Devuelve cuántos artículos cambió y cuántos ingredientes no se pudieron comprobar.
    func generarCompraDelMenu(desde: Date, hasta: Date) async throws -> (cambios: Int, sinEnlace: Int) {
        try await prepararComando()
        let r = try await api.generarCompraDelMenu(desde: desde, hasta: hasta)
        await sincronizar()
        return r
    }

    func actualizarPendientes() {
        pendientes = (try? container.mainContext.fetchCount(FetchDescriptor<OutboxEntry>())) ?? 0
    }

    func resolverConflicto(_ id: UUID, conservarMia: Bool) async {
        if conservarMia { try? await motor.resolveKeepingMine(id) } else { try? await motor.resolveUsingTheirs(id) }
        pedirSync()
    }

    /// Sincroniza al abrir y cada 30 s mientras la app está en primer plano.
    private func empezarBucle() {
        bucle?.cancel()
        bucle = Task { [weak self] in
            while !Task.isCancelled {
                await self?.sincronizar()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    func vueltaAPrimerPlano() {
        if fase == .lista { pedirSync() }
    }
}
