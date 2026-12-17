import Foundation
import SwiftData

public enum ErrorViajes: Error, Equatable { case paisNoValido, sinPersonas }

/// Un país visitado, ya fundidos los registros repetidos (dos iPhone sin conexión pueden apuntar el mismo).
public struct PaisVisitado: Identifiable, Equatable, Sendable {
    public let codigo: String
    public let personas: Set<UUID>
    public let primeraVez: String?
    public var id: String { codigo }
    public var juntos: Bool { personas.count >= 2 }
    public var anio: String? { primeraVez.map { String($0.prefix(4)) } }
}

public enum Logro: String, CaseIterable, Sendable {
    case first_country_together, five_countries_together, ten_countries_together, three_continents, five_continents
    case aurora, big_five, desert_night, first_volcano, whale_shark, altitude_4000, first_dive

    /// Los automáticos se calculan con las visitas; los demás los marca alguien.
    public var meta: Int? {
        switch self {
        case .first_country_together: 1
        case .five_countries_together: 5
        case .ten_countries_together: 10
        case .three_continents: 3
        case .five_continents: 5
        default: nil
        }
    }
    public var esManual: Bool { meta == nil }
}

public struct EstadoLogro: Identifiable, Equatable, Sendable {
    public let logro: Logro
    public let conseguido: Bool
    public let progreso: Int?
    public let fecha: String?
    public var id: String { logro.rawValue }
}

public enum Pasaporte {
    public static func visitados(_ visitas: [CountryVisit]) -> [PaisVisitado] {
        Dictionary(grouping: visitas.filter { $0.deletedAt == nil && !$0.countryCode.isEmpty }, by: \.countryCode)
            .map { codigo, v in PaisVisitado(codigo: codigo, personas: Set(v.flatMap(\.userIds)), primeraVez: v.compactMap(\.firstVisitOn).min()) }
            .sorted { ($0.primeraVez ?? "9999", $0.codigo) < ($1.primeraVez ?? "9999", $1.codigo) }
    }

    public static func porContinente(_ visitados: [PaisVisitado]) -> [Continente: Int] {
        visitados.reduce(into: [:]) { r, v in if let p = Paises.buscar(v.codigo) { r[p.continente, default: 0] += 1 } }
    }

    /// Los logros de visitas cuentan solo lo hecho juntos.
    public static func logros(_ visitados: [PaisVisitado], marcados: [AchievementUnlock]) -> [EstadoLogro] {
        let juntos = visitados.filter(\.juntos)
        let continentes = porContinente(juntos).count
        let manuales = Dictionary(grouping: marcados.filter { $0.deletedAt == nil }, by: \.achievementKey)
        return Logro.allCases.map { l in
            if let meta = l.meta {
                let hecho = l == .three_continents || l == .five_continents ? continentes : juntos.count
                return EstadoLogro(logro: l, conseguido: hecho >= meta, progreso: min(hecho, meta), fecha: nil)
            }
            let fecha = manuales[l.rawValue]?.map(\.unlockedOn).min()
            return EstadoLogro(logro: l, conseguido: fecha != nil, progreso: nil, fecha: fecha)
        }
    }

    /// Destinos soñados que las dos personas quieren («me encanta» o «me gusta»).
    public static func coincidencias(_ preferencias: [DreamPref]) -> Set<UUID> {
        var quien: [UUID: Set<UUID>] = [:]
        for p in preferencias where p.deletedAt == nil && p.interest != .maybe { quien[p.destinationId, default: []].insert(p.ownerId) }
        return Set(quien.filter { $0.value.count >= 2 }.keys)
    }
}

@MainActor
public final class PasaporteRepository: SyncWriter {
    private func registros(_ codigo: String) throws -> [CountryVisit] {
        try context.fetch(FetchDescriptor<CountryVisit>(predicate: #Predicate { $0.countryCode == codigo && $0.deletedAt == nil }))
    }

    /// Apunta o corrige la visita a un país. Si había registros repetidos, quedan en uno.
    public func registrar(_ codigo: String, personas: [UUID], primeraVez: Date?) throws {
        guard Paises.buscar(codigo) != nil else { throw ErrorViajes.paisNoValido }
        let quien = Array(Set(personas)).sorted { $0.uuidString < $1.uuidString }
        guard !quien.isEmpty, quien.count <= 2 else { throw ErrorViajes.sinPersonas }
        let ya = try registros(codigo).sorted { $0.createdAt < $1.createdAt }
        let v = ya.first ?? CountryVisit(ownerId: currentUserId, countryCode: codigo, userIds: quien, now: now())
        v.userIds = quien
        v.firstVisitOn = primeraVez.map(DiaCalendario.texto)
        if ya.isEmpty { try insertar(v) } else { try tocar(v) }
        for repetido in ya.dropFirst() { try borrar(repetido) }
        try context.save()
    }

    public func quitarVisita(_ codigo: String) throws {
        for v in try registros(codigo) { try borrar(v) }
        try context.save()
    }

    /// El parche físico: en la mochila (`have`) o pendiente de conseguir.
    public func ponerParche(_ codigo: String, _ estado: PatchPhysical) throws {
        guard Paises.buscar(codigo) != nil else { throw ErrorViajes.paisNoValido }
        let ya = try context.fetch(FetchDescriptor<CountryPatch>(predicate: #Predicate { $0.countryCode == codigo && $0.deletedAt == nil })).sorted { $0.createdAt < $1.createdAt }
        let p = ya.first ?? CountryPatch(ownerId: currentUserId, countryCode: codigo, physical: estado, now: now())
        p.physical = estado
        p.obtainedOn = estado == .have ? (p.obtainedOn ?? DiaCalendario.texto(now())) : nil
        if ya.isEmpty { try insertar(p) } else { try tocar(p) }
        for repetido in ya.dropFirst() { try borrar(repetido) }
        try context.save()
    }

    /// Marca o desmarca un logro manual.
    public func alternar(_ logro: Logro) throws {
        guard logro.esManual else { return }
        let clave = logro.rawValue
        let ya = try context.fetch(FetchDescriptor<AchievementUnlock>(predicate: #Predicate { $0.achievementKey == clave && $0.deletedAt == nil }))
        if ya.isEmpty { try insertar(AchievementUnlock(ownerId: currentUserId, achievementKey: clave, unlockedOn: DiaCalendario.texto(now()), confirmedBy: [currentUserId], now: now())) }
        else { for a in ya { try borrar(a) } }
        try context.save()
    }

    @discardableResult
    public func sonar(_ codigo: String, interes: DreamInterest = .love) throws -> DreamDestination {
        guard Paises.buscar(codigo) != nil else { throw ErrorViajes.paisNoValido }
        let ya = try context.fetch(FetchDescriptor<DreamDestination>(predicate: #Predicate { $0.countryCode == codigo && $0.deletedAt == nil })).first
        let d = ya ?? DreamDestination(ownerId: currentUserId, countryCode: codigo, priority: .medium, now: now())
        if ya == nil { try insertar(d) }
        try preferir(d, interes)
        return d
    }

    /// Mi interés en un destino; no toca el de la otra persona.
    public func preferir(_ destino: DreamDestination, _ interes: DreamInterest) throws {
        let id = destino.id; let yo = currentUserId
        let mia = try context.fetch(FetchDescriptor<DreamPref>(predicate: #Predicate { $0.destinationId == id && $0.ownerId == yo && $0.deletedAt == nil })).first
        if let mia { mia.interest = interes; try tocar(mia) } else { try insertar(DreamPref(ownerId: yo, destinationId: id, interest: interes, now: now())) }
        try context.save()
    }

    /// Región, época, prioridad, presupuesto y notas de un destino soñado (son de los dos).
    public func detallar(_ destino: DreamDestination, region: String, prioridad: DreamPriority, estaciones: Set<Estacion>, presupuesto: Money?, notas: String) throws {
        let limpia = region.trimmingCharacters(in: .whitespacesAndNewlines)
        let nota = notas.trimmingCharacters(in: .whitespacesAndNewlines)
        destino.region = limpia.isEmpty ? nil : String(limpia.prefix(120))
        destino.priority = prioridad
        destino.seasons = estaciones
        destino.budgetCents = presupuesto?.cents
        destino.notes = nota.isEmpty ? nil : String(nota.prefix(1000))
        try tocar(destino)
        try context.save()
    }

    public func eliminar(_ destino: DreamDestination) throws {
        let id = destino.id; let yo = currentUserId
        for p in try context.fetch(FetchDescriptor<DreamPref>(predicate: #Predicate { $0.destinationId == id && $0.ownerId == yo && $0.deletedAt == nil })) { try borrar(p) }
        try borrar(destino)
        try context.save()
    }
}
