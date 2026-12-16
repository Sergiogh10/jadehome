import Foundation
import SwiftData

/// Escribe en SwiftData y encola cada cambio en la bandeja de salida. Las vistas solo llaman a esto.
@MainActor
public class SyncWriter {
    let context: ModelContext
    let currentUserId: UUID
    let now: @Sendable () -> Date

    public init(context: ModelContext, currentUserId: UUID, now: @escaping @Sendable () -> Date = { .now }) {
        self.context = context
        self.currentUserId = currentUserId
        self.now = now
    }

    /// Marca un registro como modificado y lo encola (varias ediciones seguidas = un solo envío).
    func tocar<M: SyncableRecord>(_ m: M) throws {
        m.updatedAt = now()
        m.pendingSync = true
        try encolar(m.id, M.entityName)
    }

    func insertar<M: SyncableRecord>(_ m: M) throws {
        context.insert(m)
        try encolar(m.id, M.entityName)
    }

    /// Borra: si nunca llegó al servidor se olvida; si no, queda una lápida que se envía.
    func borrar<M: SyncableRecord>(_ m: M) throws {
        if m.version == 0 {
            try desencolar(m.id)
            context.delete(m)
        } else {
            m.deletedAt = now()
            try tocar(m)
        }
    }

    public func pendingCount() throws -> Int { try context.fetchCount(FetchDescriptor<OutboxEntry>()) }

    private func encolar(_ id: UUID, _ entidad: String) throws {
        let existentes = try context.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.recordId == id }))
        if existentes.isEmpty { context.insert(OutboxEntry(recordId: id, entity: entidad, createdAt: now())) }
    }

    private func desencolar(_ id: UUID) throws {
        for e in try context.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.recordId == id })) { context.delete(e) }
    }
}

/// Un producto que se compra a menudo, para añadirlo con un toque.
public struct ProductoHabitual: Equatable, Sendable, Identifiable {
    public var id: String { nombre.lowercased() }
    public var nombre: String
    public var unidad: String?
    public var categoria: String?
    public var productId: UUID?
    public var veces: Int
}

@MainActor
public final class ShoppingRepository: SyncWriter {

    // MARK: Listas y tiendas

    @discardableResult
    public func crearLista(nombre: String, tienda: Store? = nil) throws -> ShoppingList {
        let l = ShoppingList(ownerId: currentUserId, name: nombre.trimmingCharacters(in: .whitespaces), storeId: tienda?.id, now: now())
        try insertar(l)
        try context.save()
        return l
    }

    public func renombrar(_ lista: ShoppingList, a nombre: String, tienda: Store?) throws {
        lista.name = nombre.trimmingCharacters(in: .whitespaces)
        lista.storeId = tienda?.id
        try tocar(lista)
        try context.save()
    }

    public func archivar(_ lista: ShoppingList, _ archivar: Bool = true) throws {
        lista.statusRaw = archivar ? "archived" : "active"
        lista.archivedAt = archivar ? now() : nil
        try tocar(lista)
        try context.save()
    }

    public func borrar(lista: ShoppingList) throws {
        let id = lista.id
        for a in try context.fetch(FetchDescriptor<ShoppingItem>(predicate: #Predicate { $0.listId == id && $0.deletedAt == nil })) { try borrar(a) }
        try borrar(lista)
        try context.save()
    }

    @discardableResult
    public func crearTienda(nombre: String, color: String, ordenCategorias: [String] = []) throws -> Store {
        let s = Store(ownerId: currentUserId, name: nombre.trimmingCharacters(in: .whitespaces), color: color, categoryOrder: ordenCategorias, now: now())
        try insertar(s)
        try context.save()
        return s
    }

    public func actualizar(tienda: Store, nombre: String, color: String, ordenCategorias: [String]) throws {
        tienda.name = nombre.trimmingCharacters(in: .whitespaces)
        tienda.color = color
        tienda.categoryOrder = ordenCategorias
        try tocar(tienda)
        try context.save()
    }

    public func borrar(tienda: Store) throws {
        let id = tienda.id
        for l in try context.fetch(FetchDescriptor<ShoppingList>(predicate: #Predicate { $0.storeId == id && $0.deletedAt == nil })) {
            l.storeId = nil
            try tocar(l)
        }
        try borrar(tienda)
        try context.save()
    }

    // MARK: Artículos

    @discardableResult
    public func anadir(a lista: ShoppingList, nombre: String, cantidad: Double? = 1, unidad: String? = nil, categoria: String? = nil, producto: Product? = nil) throws -> ShoppingItem {
        let limpio = nombre.trimmingCharacters(in: .whitespaces)
        let id = lista.id
        // Si ya está sin comprar, se suma la cantidad en vez de duplicar.
        let abiertos = try context.fetch(FetchDescriptor<ShoppingItem>(predicate: #Predicate { $0.listId == id && $0.deletedAt == nil && $0.checkedAt == nil }))
        if let existente = abiertos.first(where: { $0.name.compare(limpio, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            existente.quantity = (existente.quantity ?? 1) + (cantidad ?? 1)
            try tocar(existente)
            try context.save()
            return existente
        }
        let a = ShoppingItem(ownerId: currentUserId, listId: lista.id, name: limpio, now: now())
        a.quantity = cantidad
        a.unit = unidad ?? producto?.defaultUnit
        a.category = categoria ?? producto?.category
        a.productId = producto?.id
        a.priceCents = producto?.usualPriceCents
        a.position = (abiertos.map(\.position).max() ?? -1) + 1
        try insertar(a)
        try context.save()
        return a
    }

    /// Un toque: marca o desmarca, guardando quién y cuándo.
    public func alternar(_ articulo: ShoppingItem) throws {
        if articulo.isChecked {
            articulo.checkedAt = nil
            articulo.checkedBy = nil
        } else {
            articulo.checkedAt = now()
            articulo.checkedBy = currentUserId
        }
        try tocar(articulo)
        try context.save()
    }

    public func actualizar(_ articulo: ShoppingItem, nombre: String, cantidad: Double?, unidad: String?, categoria: String?, notas: String?, precioCents: Int64?) throws {
        articulo.name = nombre.trimmingCharacters(in: .whitespaces)
        articulo.quantity = cantidad
        articulo.unit = unidad
        articulo.category = categoria
        articulo.notes = notas
        articulo.priceCents = precioCents
        try tocar(articulo)
        try context.save()
    }

    public func borrar(articulo: ShoppingItem) throws {
        try borrar(articulo)
        try context.save()
    }

    /// «Vaciar comprados»: quita de la lista lo que ya está marcado. El historial lo conserva el servidor.
    public func vaciarComprados(de lista: ShoppingList) throws {
        let id = lista.id
        for a in try context.fetch(FetchDescriptor<ShoppingItem>(predicate: #Predicate { $0.listId == id && $0.deletedAt == nil && $0.checkedAt != nil })) { try borrar(a) }
        try context.save()
    }

    // MARK: Consultas

    public func listas(archivadas: Bool = false) throws -> [ShoppingList] {
        let raw = archivadas ? "archived" : "active"
        return try context.fetch(FetchDescriptor<ShoppingList>(predicate: #Predicate { $0.deletedAt == nil && $0.statusRaw == raw }, sortBy: [SortDescriptor(\.createdAt)]))
    }

    public func articulos(de lista: ShoppingList) throws -> [ShoppingItem] {
        let id = lista.id
        return try context.fetch(FetchDescriptor<ShoppingItem>(predicate: #Predicate { $0.listId == id && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.position)]))
    }

    /// Lo que más se ha comprado: nombres con ≥ `minimo` veces marcadas como comprado, de más a menos.
    public func habituales(limite: Int = 12, minimo: Int = 2) throws -> [ProductoHabitual] {
        let comprados = try context.fetch(FetchDescriptor<ShoppingItem>(predicate: #Predicate { $0.checkedAt != nil }))
        var cuentas: [String: ProductoHabitual] = [:]
        for a in comprados {
            let clave = a.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            var h = cuentas[clave] ?? ProductoHabitual(nombre: a.name, unidad: a.unit, categoria: a.category, productId: a.productId, veces: 0)
            h.veces += 1
            cuentas[clave] = h
        }
        return cuentas.values.filter { $0.veces >= minimo }.sorted { ($0.veces, $1.nombre) > ($1.veces, $0.nombre) }.prefix(limite).map { $0 }
    }

    /// Historial: artículos comprados, del más reciente al más antiguo.
    public func historial(limite: Int = 200) throws -> [ShoppingItem] {
        var d = FetchDescriptor<ShoppingItem>(predicate: #Predicate { $0.checkedAt != nil }, sortBy: [SortDescriptor(\.checkedAt, order: .reverse)])
        d.fetchLimit = limite
        return try context.fetch(d)
    }

    // MARK: Productos

    @discardableResult
    public func crearProducto(nombre: String, categoria: String? = nil, unidad: String? = nil, codigo: String? = nil) throws -> Product {
        let p = Product(ownerId: currentUserId, name: nombre.trimmingCharacters(in: .whitespaces), now: now())
        p.category = categoria
        p.defaultUnit = unidad
        p.barcode = codigo
        try insertar(p)
        try context.save()
        return p
    }
}
