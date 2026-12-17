import Foundation
import SwiftData

public enum ErrorDeseos: Error, Equatable { case nombreVacio, enlaceNoValido, noEsTuyo, deseoPropio }

public enum Regalos {
    /// Regalos sin entregar, primero los que tienen fecha más cercana.
    public static func pendientes(_ reservas: [GiftReservation]) -> [GiftReservation] {
        reservas.filter { $0.deletedAt == nil && $0.status != .delivered }
            .sorted { ($0.deliverOn ?? "9999", $0.createdAt) < ($1.deliverOn ?? "9999", $1.createdAt) }
    }

    public static let prefijoAviso = "gift."

    /// Aviso local la víspera de la entrega, a las 20:00. El texto lo pone quien llama y es genérico:
    /// la otra persona puede ver la pantalla bloqueada (docs/PRIVACY.md §4).
    public static func recordatorios(_ reservas: [GiftReservation], titulo: String, cuerpo: String, calendario: Calendar = .jade) -> [ReminderItem] {
        pendientes(reservas).compactMap { r in
            guard let dia = DiaCalendario.fecha(r.deliverOn), let vispera = calendario.date(byAdding: .day, value: -1, to: dia),
                  let hora = calendario.date(bySettingHour: 20, minute: 0, second: 0, of: vispera) else { return nil }
            return ReminderItem(id: "\(prefijoAviso)\(r.id.uuidString.lowercased()).\(r.deliverOn ?? "")", fireDate: hora, title: titulo, body: cuerpo)
        }
    }

    public enum Aviso: Equatable, Sendable { case yaNoEstaEnLaLista, yaLoTiene }

    /// Lo que quien regala debe saber del deseo que reservó.
    public static func aviso(_ deseo: Wish?) -> Aviso? {
        guard let deseo, deseo.deletedAt == nil else { return .yaNoEstaEnLaLista }
        return deseo.obtained ? .yaLoTiene : nil
    }

    /// Acepta solo enlaces web; si falta el esquema se asume `https`.
    public static func enlace(_ texto: String) throws -> String? {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let completo = t.contains("://") ? t : "https://" + t
        guard let u = URL(string: completo), ["http", "https"].contains(u.scheme?.lowercased()), u.host?.contains(".") == true, completo.count <= 500 else { throw ErrorDeseos.enlaceNoValido }
        return completo
    }
}

public struct FiltroPlanes: Equatable, Sendable {
    public var categoria: PlanCategory?
    public var presupuestoMaximo: Money?
    public var estacion: Season?
    public var minutosMaximos: Int?
    public var soloCoincidencias = false
    public init() {}
}

public enum Planes {
    /// Planes marcados como favoritos por las dos personas.
    public static func coincidencias(_ favoritos: [PlanFavorite]) -> Set<UUID> {
        var quien: [UUID: Set<UUID>] = [:]
        for f in favoritos where f.deletedAt == nil { quien[f.planId, default: []].insert(f.ownerId) }
        return Set(quien.filter { $0.value.count >= 2 }.keys)
    }

    /// Planes pendientes que cumplen el filtro. Un plan sin presupuesto, duración o estación vale para cualquiera.
    public static func candidatos(_ planes: [Plan], favoritos: [PlanFavorite], filtro: FiltroPlanes) -> [Plan] {
        let comunes = coincidencias(favoritos)
        return planes.filter { p in
            guard p.deletedAt == nil, p.status == .pending else { return false }
            if let c = filtro.categoria, p.category != c { return false }
            if let max = filtro.presupuestoMaximo, let b = p.budgetCents, b > max.cents { return false }
            if let e = filtro.estacion, !p.seasons.isEmpty, !p.seasons.contains(e) { return false }
            if let m = filtro.minutosMaximos, let d = p.durationMinutes, d > m { return false }
            if filtro.soloCoincidencias, !comunes.contains(p.id) { return false }
            return true
        }
    }
}

@MainActor
public final class DeseosRepository: SyncWriter {
    @discardableResult
    public func crear(nombre: String, tipo: WishType = .product, prioridad: WishPriority = .medium, precio: Money? = nil, enlace: String = "") throws -> Wish {
        let n = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { throw ErrorDeseos.nombreVacio }
        let d = Wish(ownerId: currentUserId, name: String(n.prefix(120)), type: tipo, priority: prioridad, addedOn: now(), now: now())
        d.approxPriceCents = precio?.cents
        d.url = try Regalos.enlace(enlace)
        try insertar(d)
        try context.save()
        return d
    }

    private func exigirPropio(_ d: Wish) throws { guard d.ownerId == currentUserId else { throw ErrorDeseos.noEsTuyo } }
    public func guardar(_ d: Wish) throws { try exigirPropio(d); try tocar(d); try context.save() }
    public func eliminar(_ d: Wish) throws { try exigirPropio(d); try borrarFotos(d.id); try borrar(d); try context.save() }

    private func borrarFotos(_ deseo: UUID) throws {
        for f in try context.fetch(FetchDescriptor<WishImage>(predicate: #Predicate { $0.wishId == deseo && $0.deletedAt == nil })) { try borrar(f) }
    }

    /// Una foto por deseo: la nueva sustituye a la anterior. Con `nil` se quita.
    public func ponerFoto(_ datos: Data?, en d: Wish, almacen: FotosLocales = FotosLocales()) throws {
        try exigirPropio(d)
        try borrarFotos(d.id)
        if let datos { try insertar(WishImage(ownerId: currentUserId, wishId: d.id, attachmentId: try almacen.guardarPendiente(datos), now: now())) }
        try context.save()
    }

    /// Reserva en secreto un deseo de la otra persona. No toca el deseo.
    @discardableResult
    public func reservar(_ d: Wish, ocasion: GiftOccasion = .other, entrega: Date? = nil) throws -> GiftReservation {
        guard d.ownerId != currentUserId else { throw ErrorDeseos.deseoPropio }
        if let ya = try reserva(de: d.id) { return ya }
        let r = GiftReservation(ownerId: currentUserId, wishId: d.id, occasion: ocasion, now: now())
        r.deliverOn = entrega.map(DiaCalendario.texto)
        try insertar(r)
        try context.save()
        return r
    }

    public func reserva(de deseo: UUID) throws -> GiftReservation? {
        let yo = currentUserId
        return try context.fetch(FetchDescriptor<GiftReservation>(predicate: #Predicate { $0.wishId == deseo && $0.ownerId == yo && $0.deletedAt == nil })).first
    }

    public func guardar(_ r: GiftReservation) throws {
        if r.status != .reserved, r.boughtOn == nil { r.boughtOn = DiaCalendario.texto(now()) }
        try tocar(r); try context.save()
    }

    public func cancelar(_ r: GiftReservation) throws { try borrar(r); try context.save() }
}

@MainActor
public final class PlanesRepository: SyncWriter {
    @discardableResult
    public func crear(titulo: String, categoria: PlanCategory, presupuesto: Money? = nil) throws -> Plan {
        let t = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw ErrorDeseos.nombreVacio }
        let p = Plan(ownerId: currentUserId, title: String(t.prefix(120)), category: categoria, now: now())
        p.budgetCents = presupuesto?.cents
        try insertar(p)
        try context.save()
        return p
    }

    public func guardar(_ p: Plan) throws { try tocar(p); try context.save() }

    public func marcarHecho(_ p: Plan, _ hecho: Bool = true, valoracion: Int? = nil) throws {
        p.status = hecho ? .done : .pending
        p.doneOn = hecho ? DiaCalendario.texto(now()) : nil
        p.rating = hecho ? valoracion.map { min(5, max(1, $0)) } : nil
        try guardar(p)
    }

    /// Borra el plan, mi favorito y sus apariciones en colecciones (el favorito ajeno solo lo borra su dueño).
    public func eliminar(_ p: Plan) throws {
        let id = p.id; let yo = currentUserId
        for f in try context.fetch(FetchDescriptor<PlanFavorite>(predicate: #Predicate { $0.planId == id && $0.ownerId == yo && $0.deletedAt == nil })) { try borrar(f) }
        for i in try context.fetch(FetchDescriptor<PlanCollectionItem>(predicate: #Predicate { $0.planId == id && $0.deletedAt == nil })) { try borrar(i) }
        try borrar(p)
        try context.save()
    }

    public func alternarFavorito(_ p: Plan) throws {
        let id = p.id; let yo = currentUserId
        let mios = try context.fetch(FetchDescriptor<PlanFavorite>(predicate: #Predicate { $0.planId == id && $0.ownerId == yo && $0.deletedAt == nil }))
        if mios.isEmpty { try insertar(PlanFavorite(ownerId: yo, planId: id, now: now())) }
        else { for f in mios { try borrar(f) } }
        try context.save()
    }

    @discardableResult
    public func crearColeccion(_ nombre: String, icono: String = "square.stack") throws -> PlanCollection {
        let n = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { throw ErrorDeseos.nombreVacio }
        let c = PlanCollection(ownerId: currentUserId, name: String(n.prefix(80)), icon: icono, now: now())
        try insertar(c)
        try context.save()
        return c
    }

    public func alternar(_ p: Plan, en c: PlanCollection) throws {
        let pid = p.id; let cid = c.id
        let ya = try context.fetch(FetchDescriptor<PlanCollectionItem>(predicate: #Predicate { $0.planId == pid && $0.collectionId == cid && $0.deletedAt == nil }))
        if ya.isEmpty { try insertar(PlanCollectionItem(ownerId: currentUserId, collectionId: cid, planId: pid, now: now())) }
        else { for i in ya { try borrar(i) } }
        try context.save()
    }

    public func eliminar(_ c: PlanCollection) throws {
        let id = c.id
        for i in try context.fetch(FetchDescriptor<PlanCollectionItem>(predicate: #Predicate { $0.collectionId == id && $0.deletedAt == nil })) { try borrar(i) }
        try borrar(c)
        try context.save()
    }
}
