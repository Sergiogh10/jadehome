import Foundation
import SwiftData

/// Cuidado de la mascota. Los dos escriben sobre los mismos datos, así que «Ha comido» se ve al momento en el otro móvil.
@MainActor
public final class PetRepository: SyncWriter {

    @discardableResult
    public func crearMascota(nombre: String, especie: Species = .cat, nacimiento: Date? = nil, raza: String? = nil) throws -> Pet {
        let p = Pet(ownerId: currentUserId, name: nombre.trimmingCharacters(in: .whitespaces), species: especie, now: now())
        p.birthDate = nacimiento.map(DiaCalendario.texto)
        p.breed = raza?.isEmpty == false ? raza : nil
        try insertar(p)
        try context.save()
        return p
    }

    public func guardar(_ p: Pet) throws { try tocar(p); try context.save() }

    public func mascotas() throws -> [Pet] {
        try context.fetch(FetchDescriptor<Pet>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt)]))
    }

    /// Registra una acción. `detalle` distingue los cuidados («Arenero limpio», «Cepillado»); el peso exige `kg`.
    @discardableResult
    public func registrar(_ tipo: PetEventType, de pet: Pet, detalle: String? = nil, kg: Double? = nil, proxima: Date? = nil, cuando: Date? = nil) throws -> PetEvent {
        let e = PetEvent(ownerId: currentUserId, petId: pet.id, type: tipo, occurredAt: cuando ?? now(), performedBy: currentUserId, now: now())
        e.details = detalle?.isEmpty == false ? detalle : nil
        e.value = tipo == .weight ? kg : nil
        e.nextDueOn = proxima.map(DiaCalendario.texto)
        try insertar(e)
        try context.save()
        return e
    }

    /// Deshace un registro (por ejemplo, un toque equivocado en «Ha comido»).
    public func deshacer(_ e: PetEvent) throws { try borrar(e); try context.save() }

    public func eventos(de pet: Pet) throws -> [PetEvent] {
        let id = pet.id
        return try context.fetch(FetchDescriptor<PetEvent>(predicate: #Predicate { $0.petId == id && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.occurredAt, order: .reverse)]))
    }

    @discardableResult
    public func crearRutina(para pet: Pet, tipo: PetEventType, nombre: String, hora: String?, rrule: String = "FREQ=DAILY", dosis: String? = nil) throws -> PetSchedule {
        let r = PetSchedule(ownerId: currentUserId, petId: pet.id, type: tipo, name: nombre, rrule: rrule, timeOfDay: hora, now: now())
        r.dose = dosis
        try insertar(r)
        try context.save()
        return r
    }

    public func rutinas(de pet: Pet) throws -> [PetSchedule] {
        let id = pet.id
        return try context.fetch(FetchDescriptor<PetSchedule>(predicate: #Predicate { $0.petId == id && $0.deletedAt == nil && $0.active }, sortBy: [SortDescriptor(\.timeOfDay)]))
    }
}

/// Lo que enseña la pantalla de Jade, calculado sobre los eventos ya cargados (sin tocar la base).
public enum ResumenMascota {
    /// Última acción de un tipo (y, si se indica, con ese detalle: «Arenero limpio» frente a «Cepillado»).
    public static func ultima(_ e: [PetEvent], _ tipo: PetEventType, detalle: String? = nil) -> PetEvent? {
        e.filter { $0.deletedAt == nil && $0.type == tipo && (detalle == nil || $0.details == detalle) }.max { $0.occurredAt < $1.occurredAt }
    }

    /// Comidas del día, de la más antigua a la más reciente.
    public static func comidasDeHoy(_ e: [PetEvent], hoy: Date = .now, calendario: Calendar = .jade) -> [PetEvent] {
        e.filter { $0.deletedAt == nil && $0.type == .fed && calendario.isDate($0.occurredAt, inSameDayAs: hoy) }.sorted { $0.occurredAt < $1.occurredAt }
    }

    /// Serie de pesos (kg) en orden cronológico.
    public static func pesos(_ e: [PetEvent]) -> [(fecha: Date, kg: Double)] {
        e.filter { $0.deletedAt == nil && $0.type == .weight }.compactMap { ev in ev.value.map { (ev.occurredAt, $0) } }.sorted { $0.0 < $1.0 }
    }

    /// Tendencia entre las dos últimas pesadas: estable si la diferencia es de 100 g o menos.
    public enum Tendencia: Sendable { case estable, sube, baja }
    public static func tendencia(_ pesos: [(fecha: Date, kg: Double)]) -> Tendencia? {
        guard pesos.count >= 2 else { return nil }
        let d = pesos[pesos.count - 1].kg - pesos[pesos.count - 2].kg
        return abs(d) <= 0.1 ? .estable : (d > 0 ? .sube : .baja)
    }

    /// Próximos avisos de salud: el último evento de cada tipo y detalle que traiga `nextDueOn`, de la fecha más cercana a la más lejana.
    public static func proximos(_ e: [PetEvent]) -> [PetEvent] {
        var ultimos: [String: PetEvent] = [:]
        for ev in e where ev.deletedAt == nil {
            let k = "\(ev.typeRaw)|\(ev.details ?? "")"
            if let previo = ultimos[k], previo.occurredAt >= ev.occurredAt { continue }
            ultimos[k] = ev
        }
        return ultimos.values.filter { $0.nextDueOn != nil }.sorted { ($0.nextDueOn ?? "") < ($1.nextDueOn ?? "") }
    }
}
