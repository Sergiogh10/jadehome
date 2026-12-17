import Foundation
import SwiftData
import Testing
@testable import JadeCore

@MainActor
private func entorno() throws -> (container: ModelContainer, repo: ViajesRepository, yo: UUID, otra: UUID) {
    let c = try JadeSchema.container(inMemory: true)
    let yo = UUID.v7()
    return (c, ViajesRepository(context: c.mainContext, currentUserId: yo), yo, .v7())
}

@MainActor
@Suite("Viajes")
struct ViajesTests {
    @Test("terminar un viaje apunta sus países sin duplicar ni quitar personas")
    func terminar() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let ctx = ent.container.mainContext
        ctx.insert(CountryVisit(ownerId: ent.otra, countryCode: "JP", userIds: [ent.otra]))
        let v = try ent.repo.crear(titulo: "Asia", paises: ["JP", "TH", "XX"], personas: [ent.yo, ent.otra], salida: .now, vuelta: .now)
        #expect(v.countries == ["JP", "TH"])
        try ent.repo.terminar(v)
        try ent.repo.terminar(v)
        let visitados = Pasaporte.visitados(try ctx.fetch(FetchDescriptor<CountryVisit>()))
        #expect(visitados.map(\.codigo).sorted() == ["JP", "TH"])
        #expect(visitados.filter { $0.juntos }.count == 2)
    }

    @Test("el gasto suma reservas pagadas y gastos comunes enlazados, una sola vez")
    func gasto() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let ctx = ent.container.mainContext
        let v = try ent.repo.crear(titulo: "Japón", paises: ["JP"], personas: [ent.yo], salida: nil, vuelta: nil)
        try ent.repo.guardarReserva(nil, viaje: v.id, tipo: .flight, proveedor: "Vuelo", localizador: "", cuando: nil, origen: "", destino: "", coste: Money(cents: 1000), pagada: true, confirmada: true)
        try ent.repo.guardarReserva(nil, viaje: v.id, tipo: .hotel, proveedor: "Hotel", localizador: "", cuando: nil, origen: "", destino: "", coste: Money(cents: 500), pagada: false, confirmada: false)
        let comun = FinTransaction(ownerId: ent.yo, scope: .family, accountId: .v7(), type: .expense, amount: Money(cents: 300), date: .now)
        let mio = FinTransaction(ownerId: ent.yo, scope: .personal, accountId: .v7(), type: .expense, amount: Money(cents: 900), date: .now)
        ctx.insert(comun); ctx.insert(mio)
        try ent.repo.enlazarGasto(comun, a: v.id)
        try ent.repo.enlazarGasto(comun, a: v.id)
        try ent.repo.enlazarGasto(mio, a: v.id)
        let enlaces = try ctx.fetch(FetchDescriptor<EntityLink>())
        #expect(enlaces.count == 1)
        let g = Viajes.gasto(de: v.id, reservas: try ctx.fetch(FetchDescriptor<Booking>()), enlaces: enlaces + enlaces, movimientos: [comun, mio])
        #expect(g.total == Money(cents: 1300))
    }

    @Test("fechas al revés, días que faltan y siguiente viaje")
    func fechas() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let hoy = DiaCalendario.fecha("2027-01-01")!
        #expect(throws: ErrorViaje.fechasAlReves) { _ = try ent.repo.crear(titulo: "x", paises: [], personas: [ent.yo], salida: DiaCalendario.fecha("2027-02-02"), vuelta: hoy) }
        let lejos = try ent.repo.crear(titulo: "B", paises: [], personas: [ent.yo], salida: DiaCalendario.fecha("2027-06-01"), vuelta: nil)
        let cerca = try ent.repo.crear(titulo: "A", paises: [], personas: [ent.yo], salida: DiaCalendario.fecha("2027-01-11"), vuelta: DiaCalendario.fecha("2027-01-15"))
        #expect(Viajes.diasQueFaltan(cerca, hoy: hoy) == 10)
        #expect(Viajes.noches(cerca) == 4)
        #expect(Viajes.proximo([lejos, cerca])?.id == cerca.id)
        try ent.repo.anadirEquipaje(a: cerca.id, nombre: "Pasaportes", de: nil)
        try ent.repo.eliminar(cerca)
        let quedan = try ent.container.mainContext.fetch(FetchDescriptor<PackingItem>()).filter { $0.deletedAt == nil }
        #expect(quedan.isEmpty)
    }
}

@MainActor
@Suite("Destinos soñados")
struct DestinoTests {
    @Test("los detalles se guardan ordenados y los vacíos quedan sin valor")
    func detalles() throws {
        let c = try JadeSchema.container(inMemory: true)
        let repo = PasaporteRepository(context: c.mainContext, currentUserId: .v7())
        let d = try repo.sonar("JP")
        try repo.detallar(d, region: " Kioto ", prioridad: .high, estaciones: [.autumn, .spring], presupuesto: Money(cents: 300_000), notas: "  ")
        #expect(d.region == "Kioto")
        #expect(d.seasonsRaw == "spring,autumn")
        #expect(d.budgetCents == 300_000)
        #expect(d.notes == nil)
        withExtendedLifetime(c) {}
    }
}
