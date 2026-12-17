import Foundation
import SwiftData
import Testing
@testable import JadeCore

@MainActor
private func entorno() throws -> (container: ModelContainer, repo: PasaporteRepository, yo: UUID, otra: UUID) {
    let c = try JadeSchema.container(inMemory: true)
    let yo = UUID.v7()
    return (c, PasaporteRepository(context: c.mainContext, currentUserId: yo), yo, .v7())
}

@MainActor
@Suite("Pasaporte")
struct PasaporteTests {
    @Test("la tabla de países no repite códigos y da nombres en español")
    func paises() {
        #expect(Set(Paises.todos.map(\.codigo)).count == Paises.todos.count)
        #expect(Paises.todos.count > 195)
        #expect(Paises.buscar("IS")?.nombre == "Islandia")
        #expect(Paises.buscar(Paises.escocia)?.continente == .europa)
    }

    @Test("registrar dos veces el mismo país no lo duplica; se cuentan los de las dos personas")
    func visitas() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let ctx = ent.container.mainContext
        ctx.insert(CountryVisit(ownerId: ent.otra, countryCode: "IS", userIds: [ent.otra]))
        ctx.insert(CountryVisit(ownerId: ent.yo, countryCode: "IS", userIds: [ent.yo]))
        var v = Pasaporte.visitados(try ctx.fetch(FetchDescriptor<CountryVisit>()))
        #expect(v.count == 1 && v[0].juntos)
        try ent.repo.registrar("IS", personas: [ent.yo, ent.otra], primeraVez: nil)
        try ent.repo.registrar("JP", personas: [ent.yo], primeraVez: nil)
        let todas = try ctx.fetch(FetchDescriptor<CountryVisit>())
        #expect(todas.filter { $0.deletedAt == nil && $0.countryCode == "IS" }.count == 1)
        v = Pasaporte.visitados(todas)
        #expect(v.filter(\.juntos).map(\.codigo) == ["IS"])
        #expect(Pasaporte.porContinente(v)[.asia] == 1)
        #expect(throws: ErrorViajes.paisNoValido) { try ent.repo.registrar("ZZ", personas: [ent.yo], primeraVez: nil) }
        #expect(throws: ErrorViajes.sinPersonas) { try ent.repo.registrar("PE", personas: [], primeraVez: nil) }
    }

    @Test("logros automáticos solo con lo vivido juntos; los manuales se marcan y desmarcan")
    func logros() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let ctx = ent.container.mainContext
        try ent.repo.registrar("IS", personas: [ent.yo, ent.otra], primeraVez: nil)
        try ent.repo.registrar("JP", personas: [ent.yo], primeraVez: nil)
        func estado(_ l: Logro) throws -> EstadoLogro {
            let visitas = Pasaporte.visitados(try ctx.fetch(FetchDescriptor<CountryVisit>()))
            return Pasaporte.logros(visitas, marcados: try ctx.fetch(FetchDescriptor<AchievementUnlock>())).first { $0.logro == l }!
        }
        #expect(try estado(.first_country_together).conseguido)
        #expect(try estado(.ten_countries_together).progreso == 1)
        #expect(try estado(.three_continents).progreso == 1)
        try ent.repo.alternar(.aurora)
        #expect(try estado(.aurora).conseguido)
        try ent.repo.alternar(.aurora)
        #expect(try !estado(.aurora).conseguido)
    }

    @Test("un destino soñado por los dos es coincidencia y cada persona cambia solo lo suyo")
    func suenos() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let ctx = ent.container.mainContext
        let d = try ent.repo.sonar("PE")
        #expect(try ent.repo.sonar("PE", interes: .like).id == d.id)
        let deElla = DreamPref(ownerId: ent.otra, destinationId: d.id, interest: .love)
        ctx.insert(deElla)
        #expect(Pasaporte.coincidencias(try ctx.fetch(FetchDescriptor<DreamPref>())) == [d.id])
        try ent.repo.preferir(d, .maybe)
        #expect(deElla.interest == .love)
        #expect(Pasaporte.coincidencias(try ctx.fetch(FetchDescriptor<DreamPref>())).isEmpty)
        try ent.repo.ponerParche("PE", .have)
        try ent.repo.ponerParche("PE", .pending)
        let parches = try ctx.fetch(FetchDescriptor<CountryPatch>())
        #expect(parches.count == 1 && parches[0].obtainedOn == nil)
    }
}
