import Foundation
import SwiftData

/// Semana de lunes a domingo (docs/ROADMAP.md, Fase 3).
public enum Semana {
    /// Lunes de la semana que contiene `dia`.
    public static func lunes(de dia: Date, calendario: Calendar = .jade) -> Date {
        let inicio = calendario.startOfDay(for: dia)
        let dias = (calendario.component(.weekday, from: inicio) + 5) % 7 // lunes = 0
        return calendario.date(byAdding: .day, value: -dias, to: inicio) ?? inicio
    }

    public static func dias(desde lunes: Date, calendario: Calendar = .jade) -> [Date] {
        (0..<7).compactMap { calendario.date(byAdding: .day, value: $0, to: lunes) }
    }
}

/// Una línea de la corrección previa a descontar de la despensa.
public struct LineaConsumo: Identifiable, Sendable, Equatable {
    public var id: UUID { pantryItemId }
    public let pantryItemId: UUID
    public let nombre: String
    public let unidad: String?
    /// Seguimiento exacto: lo que hay ahora. `nil` si el seguimiento es simple.
    public let enCasa: Double?
    /// Seguimiento exacto: lo que se descontará (editable).
    public var cantidad: Double?
    /// Seguimiento simple: cómo quedará (editable). `nil` = no tocar.
    public var nivel: Level?
    public var esExacto: Bool { enCasa != nil }
}

/// Qué proponer descontar al cocinar: ingredientes × comensales frente a la despensa. Solo propone; la persona corrige.
public enum PropuestaCocinado {
    public static func lineas(receta: Recipe, ingredientes: [RecipeIngredient], comensales: Int, despensa: [PantryItem], productos: [Product]) -> [LineaConsumo] {
        var lineas: [LineaConsumo] = []
        var yaPropuestos = Set<UUID>()
        for i in ingredientes where !i.optional {
            guard let producto = i.productId else { continue }
            let nombre = productos.first { $0.id == producto }?.name ?? i.name
            let necesita = i.quantity.map { Escalado.cantidad($0, base: receta.servings, comensales: comensales) }
            for existencia in despensa where existencia.deletedAt == nil && existencia.productId == producto && !yaPropuestos.contains(existencia.id) {
                if let q = existencia.quantity {
                    // Solo se propone si se puede comparar (misma unidad); si no, la persona lo añade a mano.
                    guard let necesita, (existencia.unit ?? "").lowercased() == (i.unit ?? "").lowercased(), q > 0 else { continue }
                    yaPropuestos.insert(existencia.id)
                    lineas.append(LineaConsumo(pantryItemId: existencia.id, nombre: nombre, unidad: existencia.unit, enCasa: q, cantidad: min(necesita, q), nivel: nil))
                    break // con una ubicación basta: no se descuenta dos veces lo mismo
                } else if existencia.level == .available || existencia.level == .low {
                    yaPropuestos.insert(existencia.id)
                    lineas.append(LineaConsumo(pantryItemId: existencia.id, nombre: nombre, unidad: nil, enCasa: nil, cantidad: nil, nivel: existencia.level == .low ? .out : .low))
                    break
                }
            }
        }
        return lineas
    }
}

/// Menú semanal: momentos configurables y comidas por día.
@MainActor
public final class MealPlanRepository: SyncWriter {

    /// Crea Desayuno (apagado), Comida y Cena la primera vez, cuando la persona lo pide.
    @discardableResult
    public func prepararMomentos() throws -> [MealSlot] {
        let actuales = try momentos()
        guard actuales.isEmpty else { return actuales }
        for (i, (nombre, activo)) in [("Desayuno", false), ("Comida", true), ("Cena", true)].enumerated() {
            let m = MealSlot(ownerId: currentUserId, name: nombre, position: i, now: now())
            m.enabled = activo
            try insertar(m)
        }
        try context.save()
        return try momentos()
    }

    public func momentos() throws -> [MealSlot] {
        try context.fetch(FetchDescriptor<MealSlot>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.position)]))
    }

    @discardableResult
    public func nuevoMomento(_ nombre: String) throws -> MealSlot {
        let m = MealSlot(ownerId: currentUserId, name: nombre.trimmingCharacters(in: .whitespaces), position: (try momentos().map(\.position).max() ?? -1) + 1, now: now())
        try insertar(m)
        try context.save()
        return m
    }

    public func activar(_ m: MealSlot, _ activo: Bool) throws { m.enabled = activo; try tocar(m); try context.save() }

    public func entradas(desde: Date, hasta: Date) throws -> [MealPlanEntry] {
        let a = DiaCalendario.texto(desde), b = DiaCalendario.texto(hasta)
        return try context.fetch(FetchDescriptor<MealPlanEntry>(
            predicate: #Predicate { $0.deletedAt == nil && $0.date >= a && $0.date <= b }, sortBy: [SortDescriptor(\.date)]
        ))
    }

    /// Pone una receta (o un texto libre) en un día y momento. Si ya había algo ahí, lo sustituye.
    @discardableResult
    public func asignar(dia: Date, momento: MealSlot, receta: Recipe? = nil, textoLibre: String? = nil, comensales: Int? = nil) throws -> MealPlanEntry {
        let libre = textoLibre?.trimmingCharacters(in: .whitespaces)
        precondition(receta != nil || libre?.isEmpty == false, "Una comida lleva una receta o un texto")
        let fecha = DiaCalendario.texto(dia)
        let slotId = momento.id
        let previas = try context.fetch(FetchDescriptor<MealPlanEntry>(predicate: #Predicate { $0.deletedAt == nil && $0.date == fecha && $0.slotId == slotId }))
        let e = previas.first ?? MealPlanEntry(ownerId: currentUserId, date: fecha, slotId: slotId, now: now())
        e.recipeId = receta?.id
        e.freeText = receta == nil ? libre : nil
        e.servings = max(1, comensales ?? receta?.servings ?? 2)
        e.cookedAt = nil
        if previas.first == nil { try insertar(e) } else { try tocar(e) }
        try context.save()
        return e
    }

    /// Hueco de hoy para «Cocinar ahora»: el momento que toca por la hora si está libre y, si no, el primero libre.
    public func huecoLibre(el dia: Date, hora: Int) throws -> MealSlot? {
        let activos = try momentos().filter(\.enabled)
        let ocupados = Set(try entradas(desde: dia, hasta: dia).map(\.slotId))
        let libres = activos.filter { !ocupados.contains($0.id) }
        let preferido = hora < 11 ? "Desayuno" : hora < 17 ? "Comida" : "Cena"
        return libres.first { $0.name == preferido } ?? libres.first
    }

    /// «Cocinar ahora» desde una receta: la apunta en el menú de hoy para poder descontar de la despensa al terminar.
    /// Devuelve `nil` si hoy no queda ningún hueco libre (no se pisa lo ya planificado).
    public func cocinarAhora(receta: Recipe, comensales: Int, ahora: Date = .now) throws -> MealPlanEntry? {
        if try momentos().isEmpty { try prepararMomentos() }
        let hora = Calendar.jade.component(.hour, from: ahora)
        guard let hueco = try huecoLibre(el: ahora, hora: hora) else { return nil }
        return try asignar(dia: ahora, momento: hueco, receta: receta, comensales: comensales)
    }

    public func cambiarComensales(_ e: MealPlanEntry, _ n: Int) throws { e.servings = max(1, n); try tocar(e); try context.save() }

    public func quitar(_ e: MealPlanEntry) throws { try borrar(e); try context.save() }
}
