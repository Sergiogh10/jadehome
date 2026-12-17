import Foundation
import SwiftData

public enum TripStatus: String, Codable, Sendable, CaseIterable { case idea, planning, booked, ongoing, done }
public enum BookingType: String, Codable, Sendable, CaseIterable { case flight, hotel, car, train, ferry, activity, insurance, transfer }
public enum ItineraryKind: String, Codable, Sendable, CaseIterable { case activity, transfer, meal, free }

public enum ErrorViaje: Error, Equatable { case nombreVacio, fechasAlReves, sinPersonas }

extension Trip {
    public var status: TripStatus { get { TripStatus(rawValue: statusRaw) ?? .idea } set { statusRaw = newValue.rawValue } }
    public var countries: [String] { get { countriesRaw.split(separator: ",").map(String.init) } set { countriesRaw = newValue.joined(separator: ",") } }
    public var participants: [UUID] {
        get { participantsRaw.split(separator: ",").compactMap { UUID(uuidString: String($0)) } }
        set { participantsRaw = newValue.map { $0.uuidString.lowercased() }.joined(separator: ",") }
    }
    public var budget: Money? { budgetCents.map { Money(cents: $0) } }
}

extension Booking {
    public var type: BookingType { get { BookingType(rawValue: typeRaw) ?? .activity } set { typeRaw = newValue.rawValue } }
}

extension ItineraryItem {
    public var kind: ItineraryKind { get { ItineraryKind(rawValue: kindRaw) ?? .activity } set { kindRaw = newValue.rawValue } }
}

/// Lo gastado en un viaje: reservas pagadas y gastos comunes enlazados.
public struct GastoViaje: Equatable, Sendable {
    public let reservas: Money
    public let comunes: Money
    public var total: Money { reservas + comunes }
}

public enum Viajes {
    /// Días que faltan para salir; `nil` sin fecha o si ya empezó.
    public static func diasQueFaltan(_ viaje: Trip, hoy: Date = .now, calendario: Calendar = .jade) -> Int? {
        guard let salida = DiaCalendario.fecha(viaje.startDate) else { return nil }
        let n = calendario.dateComponents([.day], from: calendario.startOfDay(for: hoy), to: calendario.startOfDay(for: salida)).day ?? 0
        return n >= 0 ? n : nil
    }

    public static func noches(_ viaje: Trip, calendario: Calendar = .jade) -> Int? {
        guard let a = DiaCalendario.fecha(viaje.startDate), let b = DiaCalendario.fecha(viaje.endDate), b >= a else { return nil }
        return calendario.dateComponents([.day], from: a, to: b).day
    }

    /// El siguiente viaje ya en marcha (planificando, reservado o en curso), por fecha de salida.
    public static func proximo(_ viajes: [Trip]) -> Trip? {
        viajes.filter { $0.deletedAt == nil && [.planning, .booked, .ongoing].contains($0.status) }
            .min { ($0.startDate ?? "9999", $0.createdAt) < ($1.startDate ?? "9999", $1.createdAt) }
    }

    public static func gasto(de viaje: UUID, reservas: [Booking], enlaces: [EntityLink], movimientos: [FinTransaction]) -> GastoViaje {
        let pagadas = reservas.filter { $0.tripId == viaje && $0.deletedAt == nil && $0.paid }.reduce(Money.zero) { $0 + Money(cents: $1.costCents ?? 0) }
        // Un movimiento enlazado dos veces (dos iPhone sin conexión) cuenta una sola.
        let ids = Set(enlaces.filter { $0.deletedAt == nil && $0.toId == viaje && $0.relation == "expense_of" }.map(\.fromId))
        let comunes = movimientos.filter { ids.contains($0.id) && $0.deletedAt == nil && $0.scope == .family }.reduce(Money.zero) { $0 + $1.amount }
        return GastoViaje(reservas: pagadas, comunes: comunes)
    }
}

@MainActor
public final class ViajesRepository: SyncWriter {
    @discardableResult
    public func crear(titulo: String, paises: [String], personas: [UUID], salida: Date?, vuelta: Date?) throws -> Trip {
        let v = Trip(ownerId: currentUserId, now: now())
        v.status = .planning
        try rellenar(v, titulo: titulo, paises: paises, personas: personas, salida: salida, vuelta: vuelta)
        try insertar(v)
        try context.save()
        return v
    }

    public func editar(_ v: Trip, titulo: String, paises: [String], personas: [UUID], salida: Date?, vuelta: Date?) throws {
        try rellenar(v, titulo: titulo, paises: paises, personas: personas, salida: salida, vuelta: vuelta)
        try guardar(v)
    }

    private func rellenar(_ v: Trip, titulo: String, paises: [String], personas: [UUID], salida: Date?, vuelta: Date?) throws {
        let t = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw ErrorViaje.nombreVacio }
        guard !personas.isEmpty else { throw ErrorViaje.sinPersonas }
        if let salida, let vuelta, DiaCalendario.texto(vuelta) < DiaCalendario.texto(salida) { throw ErrorViaje.fechasAlReves }
        v.title = String(t.prefix(120))
        v.countries = paises.filter { Paises.buscar($0) != nil }
        v.participants = personas
        v.startDate = salida.map(DiaCalendario.texto)
        v.endDate = vuelta.map(DiaCalendario.texto)
    }

    public func guardar(_ v: Trip) throws { try tocar(v); try context.save() }

    /// Al terminar un viaje sus países quedan visitados, sin pisar lo ya apuntado.
    public func terminar(_ v: Trip) throws {
        v.status = .done
        try tocar(v)
        for codigo in v.countries {
            let ya = try context.fetch(FetchDescriptor<CountryVisit>(predicate: #Predicate { $0.countryCode == codigo && $0.deletedAt == nil }))
            if let visita = ya.first {
                let todos = Set(ya.flatMap(\.userIds)).union(v.participants)
                if todos != Set(visita.userIds) { visita.userIds = todos.sorted { $0.uuidString < $1.uuidString }; try tocar(visita) }
            } else {
                let visita = CountryVisit(ownerId: currentUserId, countryCode: codigo, userIds: v.participants, now: now())
                visita.firstVisitOn = v.startDate
                visita.sourceRaw = VisitSource.trip.rawValue
                try insertar(visita)
            }
        }
        try context.save()
    }

    public func eliminar(_ v: Trip) throws {
        let id = v.id
        for x in try context.fetch(FetchDescriptor<ItineraryItem>(predicate: #Predicate { $0.tripId == id && $0.deletedAt == nil })) { try borrar(x) }
        for x in try context.fetch(FetchDescriptor<Booking>(predicate: #Predicate { $0.tripId == id && $0.deletedAt == nil })) { try borrar(x) }
        for x in try context.fetch(FetchDescriptor<PackingItem>(predicate: #Predicate { $0.tripId == id && $0.deletedAt == nil })) { try borrar(x) }
        for x in try context.fetch(FetchDescriptor<TripExperience>(predicate: #Predicate { $0.tripId == id && $0.deletedAt == nil })) { try borrar(x) }
        for x in try context.fetch(FetchDescriptor<EntityLink>(predicate: #Predicate { $0.toId == id && $0.deletedAt == nil })) { try borrar(x) }
        try borrar(v)
        try context.save()
    }

    private func exigirNombre(_ s: String) throws -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw ErrorViaje.nombreVacio }
        return String(t.prefix(120))
    }

    public func anadirParada(a viaje: UUID, titulo: String, dia: Date, hora: String?, lugar: String) throws {
        let p = ItineraryItem(ownerId: currentUserId, now: now())
        p.tripId = viaje; p.title = try exigirNombre(titulo); p.date = DiaCalendario.texto(dia); p.time = hora; p.kind = .activity
        p.locationName = lugar.isEmpty ? nil : String(lugar.prefix(120))
        try insertar(p)
        try context.save()
    }

    /// Reserva nueva (`existente == nil`) o editada.
    public func guardarReserva(_ existente: Booking?, viaje: UUID, tipo: BookingType, proveedor: String, localizador: String, cuando: String?, origen: String, destino: String, coste: Money?, pagada: Bool, confirmada: Bool) throws {
        let r = existente ?? Booking(ownerId: currentUserId, now: now())
        r.tripId = viaje; r.type = tipo; r.provider = try exigirNombre(proveedor)
        r.locator = localizador.isEmpty ? nil : String(localizador.prefix(60))
        r.startsAt = cuando
        r.fromPlace = origen.isEmpty ? nil : String(origen.prefix(80))
        r.toPlace = destino.isEmpty ? nil : String(destino.prefix(80))
        r.costCents = coste?.cents; r.paid = pagada; r.confirmed = confirmada
        if existente == nil { try insertar(r) } else { try tocar(r) }
        try context.save()
    }

    public func anadirEquipaje(a viaje: UUID, nombre: String, de: UUID?) throws {
        let x = PackingItem(ownerId: currentUserId, now: now())
        x.tripId = viaje; x.name = try exigirNombre(nombre); x.assigneeId = de
        try insertar(x)
        try context.save()
    }

    public func alternar(_ x: PackingItem) throws { x.packed.toggle(); try tocar(x); try context.save() }

    public func anadirExperiencia(a viaje: UUID, titulo: String) throws {
        let x = TripExperience(ownerId: currentUserId, now: now())
        x.tripId = viaje; x.title = try exigirNombre(titulo)
        try insertar(x)
        try context.save()
    }

    public func alternar(_ x: TripExperience) throws { x.done.toggle(); try tocar(x); try context.save() }

    public func enlazarGasto(_ movimiento: FinTransaction, a viaje: UUID) throws {
        guard movimiento.scope == .family else { return }
        let mid = movimiento.id
        let ya = try context.fetch(FetchDescriptor<EntityLink>(predicate: #Predicate { $0.fromId == mid && $0.toId == viaje && $0.deletedAt == nil }))
        guard ya.isEmpty else { return }
        let l = EntityLink(ownerId: currentUserId, now: now())
        l.fromEntity = "fin_transactions"; l.fromId = mid; l.toEntity = "trips"; l.toId = viaje; l.relation = "expense_of"
        try insertar(l)
        try context.save()
    }

    public func desenlazarGasto(_ movimiento: UUID, de viaje: UUID) throws {
        for l in try context.fetch(FetchDescriptor<EntityLink>(predicate: #Predicate { $0.fromId == movimiento && $0.toId == viaje && $0.deletedAt == nil })) { try borrar(l) }
        try context.save()
    }

    public func quitar(_ x: ItineraryItem) throws { try borrar(x); try context.save() }
    public func quitar(_ x: Booking) throws { try borrar(x); try context.save() }
    public func quitar(_ x: PackingItem) throws { try borrar(x); try context.save() }
    public func quitar(_ x: TripExperience) throws { try borrar(x); try context.save() }
}
