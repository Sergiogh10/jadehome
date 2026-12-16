import Foundation
import SwiftData

public struct DatosIngrediente: Sendable {
    /// `nil` para uno nuevo; con id, se actualiza el que ya existe.
    public var id: UUID?
    public var nombre: String
    public var cantidad: Double?
    public var unidad: String?
    public var opcional = false
    public var producto: UUID?
    public init(id: UUID? = nil, nombre: String, cantidad: Double? = nil, unidad: String? = nil) { self.id = id; self.nombre = nombre; self.cantidad = cantidad; self.unidad = unidad }
}

public struct DatosPaso: Sendable {
    public var id: UUID?
    public var texto: String
    public var temporizadorSegundos: Int?
    public init(id: UUID? = nil, texto: String, temporizadorSegundos: Int? = nil) { self.id = id; self.texto = texto; self.temporizadorSegundos = temporizadorSegundos }
}

public struct DatosReceta: Sendable {
    public var nombre: String
    public var comensales = 2
    public var preparacion: Int?
    public var coccion: Int?
    public var dificultad: Difficulty = .easy
    public var categorias: [String] = []
    public var origen: String?
    public var ingredientes: [DatosIngrediente] = []
    public var pasos: [DatosPaso] = []
    public init(nombre: String) { self.nombre = nombre }
}

/// Recetario: crear y editar con sus ingredientes y pasos, favoritas, valoración y «qué me falta».
@MainActor
public final class RecipeRepository: SyncWriter {

    @discardableResult
    public func guardar(_ d: DatosReceta, en existente: Recipe? = nil) throws -> Recipe {
        let r = existente ?? Recipe(ownerId: currentUserId, name: d.nombre, now: now())
        r.name = d.nombre.trimmingCharacters(in: .whitespaces)
        r.servings = max(1, d.comensales)
        r.prepMinutes = d.preparacion
        r.cookMinutes = d.coccion
        r.difficulty = d.dificultad
        r.categories = d.categorias.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        r.source = d.origen?.isEmpty == false ? d.origen : nil
        if existente == nil { try insertar(r) } else { try tocar(r) }
        try sincronizarIngredientes(d.ingredientes, de: r)
        try sincronizarPasos(d.pasos, de: r)
        try context.save()
        return r
    }

    private func sincronizarIngredientes(_ nuevos: [DatosIngrediente], de r: Recipe) throws {
        let actuales = try ingredientes(de: r)
        let conservados = Set(nuevos.compactMap(\.id))
        for i in actuales where !conservados.contains(i.id) { try borrar(i) }
        for (pos, d) in nuevos.enumerated() where !d.nombre.trimmingCharacters(in: .whitespaces).isEmpty {
            let nombre = d.nombre.trimmingCharacters(in: .whitespaces)
            let i = actuales.first { $0.id == d.id } ?? RecipeIngredient(ownerId: currentUserId, recipeId: r.id, name: nombre, now: now())
            i.name = nombre; i.quantity = d.cantidad; i.unit = d.unidad?.isEmpty == false ? d.unidad : nil
            i.optional = d.opcional; i.position = pos
            i.productId = try d.producto ?? productoPorNombre(nombre)?.id ?? crearProducto(nombre, unidad: i.unit).id
            if actuales.contains(where: { $0.id == i.id }) { try tocar(i) } else { try insertar(i) }
        }
    }

    private func sincronizarPasos(_ nuevos: [DatosPaso], de r: Recipe) throws {
        let actuales = try pasos(de: r)
        let conservados = Set(nuevos.compactMap(\.id))
        for p in actuales where !conservados.contains(p.id) { try borrar(p) }
        for (pos, d) in nuevos.enumerated() where !d.texto.trimmingCharacters(in: .whitespaces).isEmpty {
            let p = actuales.first { $0.id == d.id } ?? RecipeStep(ownerId: currentUserId, recipeId: r.id, text: d.texto, now: now())
            p.text = d.texto.trimmingCharacters(in: .whitespaces); p.position = pos; p.timerSeconds = d.temporizadorSegundos
            if actuales.contains(where: { $0.id == p.id }) { try tocar(p) } else { try insertar(p) }
        }
    }

    /// Enlaza por nombre con el catálogo propio (sin distinguir mayúsculas ni tildes).
    private func productoPorNombre(_ nombre: String) throws -> Product? {
        let clave = Self.clave(nombre)
        return try context.fetch(FetchDescriptor<Product>(predicate: #Predicate { $0.deletedAt == nil })).first { Self.clave($0.name) == clave }
    }

    private func crearProducto(_ nombre: String, unidad: String?) throws -> Product {
        let p = Product(ownerId: currentUserId, name: nombre, now: now())
        p.defaultUnit = unidad
        try insertar(p)
        return p
    }

    nonisolated static func clave(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).trimmingCharacters(in: .whitespaces) }

    public func alternarFavorita(_ r: Recipe) throws { r.isFavorite.toggle(); try tocar(r); try context.save() }

    public func valorar(_ r: Recipe, _ estrellas: Int?) throws {
        r.rating = estrellas.map { min(5, max(0, $0)) }
        try tocar(r); try context.save()
    }

    public func borrar(receta r: Recipe) throws {
        for i in try ingredientes(de: r) { try borrar(i) }
        for p in try pasos(de: r) { try borrar(p) }
        try borrar(r)
        try context.save()
    }

    public func recetas() throws -> [Recipe] {
        try context.fetch(FetchDescriptor<Recipe>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.name)]))
    }

    public func ingredientes(de r: Recipe) throws -> [RecipeIngredient] {
        let id = r.id
        return try context.fetch(FetchDescriptor<RecipeIngredient>(predicate: #Predicate { $0.recipeId == id && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.position)]))
    }

    public func pasos(de r: Recipe) throws -> [RecipeStep] {
        let id = r.id
        return try context.fetch(FetchDescriptor<RecipeStep>(predicate: #Predicate { $0.recipeId == id && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.position)]))
    }

    /// Añade a la compra lo que falta (o queda corto) para `comensales`, sumando a lo que ya esté pendiente. Devuelve cuántos artículos tocó.
    @discardableResult
    public func anadirFaltantesALaCompra(_ r: Recipe, comensales: Int, despensa: [PantryItem]) throws -> Int {
        let compra = ShoppingRepository(context: context, currentUserId: currentUserId, now: now)
        let lista = try compra.listas().first ?? compra.crearLista(nombre: "Compra")
        var n = 0
        for i in try ingredientes(de: r) where !i.optional {
            let necesita = i.quantity.map { Escalado.cantidad($0, base: r.servings, comensales: comensales) }
            // Sin enlace a un producto no se sabe si falta: no se añade nada que no se pueda comprobar.
            guard Disponibilidad.de(i, necesita: necesita, despensa: despensa).cuentaComoFalta else { continue }
            let producto = try i.productId.flatMap { id in try context.fetch(FetchDescriptor<Product>(predicate: #Predicate { $0.id == id })).first }
            // Solo lo que queda por comprar: lo que ya hay en casa (en la misma unidad) se resta.
            let porComprar = necesita.map { max($0 - (Disponibilidad.enCasa(i, despensa: despensa) ?? 0), 0) }.flatMap { $0 > 0 ? $0 : nil } ?? necesita ?? 1
            _ = try compra.anadir(a: lista, nombre: i.name, cantidad: porComprar, unidad: i.unit, categoria: producto?.category, producto: producto)
            n += 1
        }
        return n
    }
}

/// Búsqueda del recetario por nombre, categoría o ingrediente (sin distinguir mayúsculas ni tildes).
public enum BusquedaRecetas {
    public static func filtrar(_ recetas: [Recipe], texto: String, soloFavoritas: Bool, ingredientes: [UUID: [RecipeIngredient]] = [:]) -> [Recipe] {
        let q = RecipeRepository.clave(texto)
        return recetas.filter { r in
            if soloFavoritas && !r.isFavorite { return false }
            if q.isEmpty { return true }
            if RecipeRepository.clave(r.name).contains(q) { return true }
            if r.categories.contains(where: { RecipeRepository.clave($0).contains(q) }) { return true }
            return (ingredientes[r.id] ?? []).contains { RecipeRepository.clave($0.name).contains(q) }
        }
    }
}
