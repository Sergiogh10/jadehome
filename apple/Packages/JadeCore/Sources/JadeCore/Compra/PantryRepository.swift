import Foundation
import SwiftData

/// Despensa: ubicaciones, existencias, controles rápidos, caducidades y agotados.
/// La reposición automática la hace el servidor al sincronizar (docs/DATA_MODEL.md §6).
@MainActor
public final class PantryRepository: SyncWriter {

    public static let ubicacionesPorDefecto: [(nombre: String, icono: String)] = [
        ("Despensa", "cabinet"), ("Frigorífico", "refrigerator"), ("Congelador", "snowflake"),
        ("Limpieza", "sparkles"), ("Higiene", "shower"), ("Jade", "pawprint"),
    ]

    // MARK: Ubicaciones

    @discardableResult
    public func crearUbicacion(nombre: String, icono: String) throws -> PantryLocation {
        let posicion = (try ubicaciones().map(\.position).max() ?? -1) + 1
        let u = PantryLocation(ownerId: currentUserId, name: nombre.trimmingCharacters(in: .whitespaces), icon: icono, position: posicion, now: now())
        try insertar(u)
        try context.save()
        return u
    }

    /// Crea las ubicaciones de partida si aún no hay ninguna.
    public func prepararUbicaciones() throws {
        guard try ubicaciones().isEmpty else { return }
        for (i, u) in Self.ubicacionesPorDefecto.enumerated() {
            let l = PantryLocation(ownerId: currentUserId, name: u.nombre, icon: u.icono, position: i, now: now())
            try insertar(l)
        }
        try context.save()
    }

    public func ubicaciones() throws -> [PantryLocation] {
        try context.fetch(FetchDescriptor<PantryLocation>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.position)]))
    }

    // MARK: Existencias

    /// Añade un producto a la despensa (o devuelve el que ya hay en esa ubicación).
    @discardableResult
    public func guardar(producto: Product, en ubicacion: PantryLocation, cantidad: Double? = nil, caduca: Date? = nil) throws -> PantryItem {
        let pid = producto.id, lid = ubicacion.id
        if let existente = try context.fetch(FetchDescriptor<PantryItem>(predicate: #Predicate { $0.productId == pid && $0.locationId == lid && $0.deletedAt == nil })).first {
            return existente
        }
        let a = PantryItem(ownerId: currentUserId, productId: pid, locationId: lid, now: now())
        a.unit = producto.defaultUnit
        a.purchasedOn = DiaCalendario.texto(now())
        a.expiresOn = caduca.map(DiaCalendario.texto)
        if producto.tracking == .exact { a.quantity = cantidad ?? 1; a.levelRaw = nil } else { a.levelRaw = Level.available.rawValue }
        try insertar(a)
        if let q = a.quantity { try registrar(a, delta: q, motivo: .correction) }
        try context.save()
        return a
    }

    /// Control rápido en seguimiento exacto: suma o resta (nunca baja de cero) y deja un movimiento.
    public func ajustar(_ a: PantryItem, delta: Double, motivo: MovementReason = .consumed) throws {
        let antes = a.quantity ?? 0
        let despues = max(0, antes + delta)
        guard despues != antes else { return }
        a.quantity = despues
        try registrar(a, delta: despues - antes, motivo: motivo)
        try tocar(a)
        try context.save()
    }

    /// Control rápido en seguimiento simple: disponible / poco / agotado.
    public func cambiarNivel(_ a: PantryItem, a nivel: Level) throws {
        guard a.level != nivel else { return }
        a.level = nivel
        try tocar(a)
        try context.save()
    }

    public func fijarCaducidad(_ a: PantryItem, _ fecha: Date?) throws {
        a.expiresOn = fecha.map(DiaCalendario.texto)
        try tocar(a)
        try context.save()
    }

    public func quitar(_ a: PantryItem) throws {
        try borrar(a)
        try context.save()
    }

    private func registrar(_ a: PantryItem, delta: Double, motivo: MovementReason) throws {
        try insertar(PantryMovement(ownerId: currentUserId, pantryItemId: a.id, delta: delta, reason: motivo, now: now()))
    }

    // MARK: Consultas

    public func existencias(en ubicacion: PantryLocation? = nil) throws -> [PantryItem] {
        let todas = try context.fetch(FetchDescriptor<PantryItem>(predicate: #Predicate { $0.deletedAt == nil }))
        guard let ubicacion else { return todas }
        return todas.filter { $0.locationId == ubicacion.id }
    }

    public func agotados() throws -> [PantryItem] { try existencias().filter(\.isOut) }

    /// Lo que caduca en los próximos `dias` días (o ya caducó), de más urgente a menos.
    public func caducanPronto(dias: Int = 7, hoy: Date = .now) throws -> [PantryItem] {
        let limite = Calendar.current.date(byAdding: .day, value: dias, to: hoy) ?? hoy
        return try existencias()
            .filter { ($0.expiryDate ?? .distantFuture) <= limite }
            .sorted { ($0.expiryDate ?? .distantFuture) < ($1.expiryDate ?? .distantFuture) }
    }

    /// Días hasta la caducidad: negativo si ya caducó, nulo si no tiene.
    public static func diasHastaCaducar(_ a: PantryItem, hoy: Date = .now) -> Int? {
        guard let f = a.expiryDate else { return nil }
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: hoy), to: cal.startOfDay(for: f)).day
    }

    /// Producto del catálogo propio con ese código de barras (sin servicios externos).
    public func producto(codigo: String) throws -> Product? {
        let c = codigo.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty else { return nil }
        return try context.fetch(FetchDescriptor<Product>(predicate: #Predicate { $0.barcode == c && $0.deletedAt == nil })).first
    }

    public func historial(de a: PantryItem) throws -> [PantryMovement] {
        let id = a.id
        return try context.fetch(FetchDescriptor<PantryMovement>(predicate: #Predicate { $0.pantryItemId == id }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
    }
}
