import Foundation

/// Fotos en este iPhone, protegidas por iOS. Las propias esperan en `pendientes` hasta que se suben;
/// las demás se descargan al verlas. No viajan por sync (docs/ARCHITECTURE.md §4.4).
public struct FotosLocales: Sendable {
    private let raiz: URL
    private var pendientesDir: URL { raiz.appendingPathComponent("pendientes", isDirectory: true) }

    public init(raiz: URL = URL.applicationSupportDirectory.appendingPathComponent("fotos", isDirectory: true)) { self.raiz = raiz }

    private func nombre(_ id: UUID) -> String { id.uuidString.lowercased() + ".jpg" }

    private func escribir(_ datos: Data, _ id: UUID, en carpeta: URL) throws {
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        #if os(iOS)
        try datos.write(to: carpeta.appendingPathComponent(nombre(id)), options: [.atomic, .completeFileProtection])
        #else
        try datos.write(to: carpeta.appendingPathComponent(nombre(id)), options: .atomic)
        #endif
    }

    public func guardarPendiente(_ datos: Data) throws -> UUID {
        let id = UUID.v7()
        try escribir(datos, id, en: pendientesDir)
        return id
    }

    public func guardar(_ datos: Data, id: UUID) throws { try escribir(datos, id, en: raiz) }

    public func leer(_ id: UUID) -> Data? {
        (try? Data(contentsOf: raiz.appendingPathComponent(nombre(id)))) ?? (try? Data(contentsOf: pendientesDir.appendingPathComponent(nombre(id))))
    }

    public var pendientes: [UUID] {
        let ficheros = (try? FileManager.default.contentsOfDirectory(atPath: pendientesDir.path)) ?? []
        return ficheros.compactMap { UUID(uuidString: String($0.dropLast(4))) }.sorted { $0.uuidString < $1.uuidString }
    }

    /// Sube lo pendiente. Un fallo deja esa foto para la próxima vez y no detiene el resto ni el sync.
    public func subirPendientes(_ subir: @Sendable (UUID, Data) async throws -> Void) async {
        for id in pendientes {
            let origen = pendientesDir.appendingPathComponent(nombre(id))
            guard let datos = try? Data(contentsOf: origen) else { continue }
            do {
                try await subir(id, datos)
                try guardar(datos, id: id)
                try FileManager.default.removeItem(at: origen)
            } catch { continue }
        }
    }

    public func borrarTodo() { try? FileManager.default.removeItem(at: raiz) }
}
