import Foundation
import SwiftData
import Testing
@testable import JadeCore

@MainActor
private func entorno() throws -> (container: ModelContainer, deseos: DeseosRepository, planes: PlanesRepository, yo: UUID, otra: UUID) {
    let c = try JadeSchema.container(inMemory: true)
    let yo = UUID.v7()
    return (c, DeseosRepository(context: c.mainContext, currentUserId: yo), PlanesRepository(context: c.mainContext, currentUserId: yo), yo, .v7())
}

@MainActor
@Suite("Deseos, regalos y planes")
struct DeseosTests {
    @Test("reservar no toca el deseo ni lo encola, y no se reserva lo propio")
    func secreto() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let ctx = ent.container.mainContext
        let deElla = Wish(ownerId: ent.otra, name: "Botas", type: .product, priority: .high, addedOn: .now)
        deElla.version = 3; deElla.pendingSync = false; ctx.insert(deElla)
        let r = try ent.deseos.reservar(deElla, ocasion: .birthday)
        #expect(try ent.deseos.reservar(deElla).id == r.id)
        #expect(!deElla.pendingSync && deElla.version == 3)
        let bandeja = try ctx.fetch(FetchDescriptor<OutboxEntry>())
        #expect(bandeja.map(\.entityName) == ["gift_reservations"])
        let mio = try ent.deseos.crear(nombre: "Libro")
        #expect(throws: ErrorDeseos.deseoPropio) { try ent.deseos.reservar(mio) }
        #expect(throws: ErrorDeseos.noEsTuyo) { try ent.deseos.eliminar(deElla) }
    }

    @Test("pendientes por fecha, avisos del deseo y fecha de compra")
    func regalos() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let a = GiftReservation(ownerId: ent.yo, wishId: .v7(), occasion: .other)
        let b = GiftReservation(ownerId: ent.yo, wishId: .v7(), occasion: .other); b.deliverOn = "2027-02-14"
        let c = GiftReservation(ownerId: ent.yo, wishId: .v7(), occasion: .other); c.status = .delivered
        #expect(Regalos.pendientes([a, b, c]).map(\.id) == [b.id, a.id])
        let avisos = Regalos.recordatorios([a, b, c], titulo: "JadeHome", cuerpo: "Recordatorio")
        #expect(avisos.map(\.id) == ["gift.\(b.id.uuidString.lowercased()).2027-02-14"])
        #expect(avisos.first.map { Calendar.jade.dateComponents([.day, .hour], from: $0.fireDate) } == DateComponents(day: 13, hour: 20))
        #expect(Regalos.aviso(nil) == .yaNoEstaEnLaLista)
        let d = Wish(ownerId: ent.otra, name: "x", type: .product, priority: .low, addedOn: .now)
        #expect(Regalos.aviso(d) == nil)
        d.obtained = true
        #expect(Regalos.aviso(d) == .yaLoTiene)
        ent.container.mainContext.insert(a); a.status = .bought
        try ent.deseos.guardar(a)
        #expect(a.boughtOn != nil)
    }

    @Test("una foto por deseo, pendiente hasta que se sube")
    func fotos() async throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let almacen = FotosLocales(raiz: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { almacen.borrarTodo() }
        let mio = try ent.deseos.crear(nombre: "Botas")
        try ent.deseos.ponerFoto(Data([1]), en: mio, almacen: almacen)
        try ent.deseos.ponerFoto(Data([2]), en: mio, almacen: almacen)
        let vivas = try ent.container.mainContext.fetch(FetchDescriptor<WishImage>(predicate: #Predicate { $0.deletedAt == nil }))
        let foto = try #require(vivas.first)
        #expect(vivas.count == 1 && almacen.leer(foto.attachmentId) == Data([2]))
        await almacen.subirPendientes { _, _ in throw ErrorDeseos.noEsTuyo }
        #expect(almacen.pendientes.contains(foto.attachmentId))
        await almacen.subirPendientes { _, _ in }
        #expect(almacen.pendientes.isEmpty && almacen.leer(foto.attachmentId) == Data([2]))
        let ajeno = Wish(ownerId: ent.otra, name: "x", type: .product, priority: .low, addedOn: .now)
        #expect(throws: ErrorDeseos.noEsTuyo) { try ent.deseos.ponerFoto(Data([3]), en: ajeno, almacen: almacen) }
    }

    @Test("solo enlaces web")
    func enlaces() throws {
        #expect(try Regalos.enlace("ejemplo.es/botas") == "https://ejemplo.es/botas")
        #expect(try Regalos.enlace("  ") == nil)
        for malo in ["javascript:alert(1)", "file:///etc/passwd", "hola"] {
            #expect(throws: ErrorDeseos.enlaceNoValido) { try Regalos.enlace(malo) }
        }
    }

    @Test("coincidencias y filtros del dado")
    func planes() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let cena = try ent.planes.crear(titulo: "Cena", categoria: .restaurants, presupuesto: Money(cents: 6000))
        let ruta = try ent.planes.crear(titulo: "Ruta", categoria: .nature)
        ruta.seasons = [.spring]
        try ent.planes.alternarFavorito(cena)
        var favs = try ent.container.mainContext.fetch(FetchDescriptor<PlanFavorite>())
        #expect(Planes.coincidencias(favs).isEmpty)
        favs.append(PlanFavorite(ownerId: ent.otra, planId: cena.id))
        #expect(Planes.coincidencias(favs) == [cena.id])
        var f = FiltroPlanes(); f.presupuestoMaximo = Money(cents: 3000)
        #expect(Planes.candidatos([cena, ruta], favoritos: favs, filtro: f).map(\.id) == [ruta.id])
        f = FiltroPlanes(); f.estacion = .winter
        #expect(Planes.candidatos([cena, ruta], favoritos: favs, filtro: f).map(\.id) == [cena.id])
        try ent.planes.marcarHecho(cena, valoracion: 9)
        #expect(cena.rating == 5 && Planes.candidatos([cena], favoritos: favs, filtro: FiltroPlanes()).isEmpty)
    }
}
