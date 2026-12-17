import Foundation
import SwiftData
import Testing
@testable import JadeCore

@MainActor
private func entorno() throws -> (container: ModelContainer, finanzas: FinanzasRepository, comun: ComunRepository, yo: UUID) {
    let c = try JadeSchema.container(inMemory: true)
    let yo = UUID.v7()
    return (c, FinanzasRepository(context: c.mainContext, currentUserId: yo), ComunRepository(context: c.mainContext, currentUserId: yo), yo)
}

@MainActor
@Suite("Dinero común")
struct ComunTests {
    @Test("la aportación suma en la común y resta en la personal; el ajuste la tiene en cuenta")
    func aportar() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let comun = try ent.finanzas.crearCuenta(nombre: "Común", tipo: .checking, ambito: .family)
        let mia = try ent.finanzas.crearCuenta(nombre: "Mía", tipo: .checking, saldoInicial: Money(cents: 100_000))
        let a = try ent.comun.aportar(Money(cents: 40_000), a: comun, desde: mia)
        let movs = try ent.finanzas.movimientos()
        #expect(Finanzas.saldo(de: comun, movimientos: movs, aportaciones: [a]).cents == 40_000)
        #expect(Finanzas.saldo(de: mia, movimientos: movs).cents == 60_000)
        #expect(movs.count == 1 && movs.first?.familyContributionId == a.id && movs.first?.scope == .personal)
        #expect(!a.syncPayload().keys.contains("accountId"))
        #expect(try ent.finanzas.ajustarSaldo(de: comun, a: Money(cents: 40_000)) == nil)
        try ent.comun.eliminar(a)
        #expect(try ent.finanzas.movimientos().isEmpty)
    }

    @Test("no se aporta a una cuenta personal ni desde una común, y lo ajeno no se borra")
    func limites() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let comun = try ent.finanzas.crearCuenta(nombre: "Común", tipo: .checking, ambito: .family)
        let mia = try ent.finanzas.crearCuenta(nombre: "Mía", tipo: .checking)
        #expect(throws: ErrorFinanzas.cuentaNoDisponible) { try ent.comun.aportar(Money(cents: 1), a: mia) }
        #expect(throws: ErrorFinanzas.cuentaNoDisponible) { try ent.comun.aportar(Money(cents: 1), a: comun, desde: comun) }
        let ajena = FamContribution(ownerId: .v7(), toAccountId: comun.id, amount: Money(cents: 5), date: .now)
        ent.container.mainContext.insert(ajena)
        #expect(throws: ErrorFinanzas.cuentaNoDisponible) { try ent.comun.eliminar(ajena) }
    }

    @Test("porcentajes del mes, fijos al mes y préstamo amortizado")
    func calculos() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let otra = UUID.v7(); let dia = DiaCalendario.fecha("2026-12-01")!
        let todas = [FamContribution(ownerId: ent.yo, toAccountId: .v7(), amount: Money(cents: 90_000), date: dia),
                     FamContribution(ownerId: otra, toAccountId: .v7(), amount: Money(cents: 60_000), date: dia)]
        let r = Comun.aportaciones(todas, mes: "2026-12", miembros: [ent.yo, otra])
        #expect(r.map(\.porcentaje) == [60, 40] && r.map(\.total.cents) == [90_000, 60_000])
        #expect(Comun.aportaciones(todas, mes: "2027-01", miembros: [ent.yo]).first?.porcentaje == 0)

        let p = try ent.comun.crearPrestamo(nombre: "Hipoteca", principal: Money(cents: 20_000_000), pendiente: Money(cents: 15_000_000), interesBp: 250, meses: 360, inicio: dia, cuota: Money(cents: 72_000))
        let seguro = try ent.comun.crearSeguro(.home, compania: "Aseguradora", prima: Money(cents: 31_200), ciclo: .yearly)
        let agua = try ent.comun.crearSuministro(.water, compania: "Agua", media: Money(cents: 3_800), ciclo: .bimonthly)
        #expect(Comun.fijosAlMes(prestamos: [p], suministros: [agua], seguros: [seguro]).cents == 72_000 + 1_900 + 2_600)
        let cuenta = try #require(try ent.finanzas.cuentas().first { $0.id == p.accountId })
        let estado = Comun.estado(p, saldo: Finanzas.saldo(de: cuenta, movimientos: []))
        #expect(estado.pendiente.cents == 15_000_000 && estado.amortizado == 25)
    }

    @Test("las categorías de partida son independientes por ámbito")
    func categorias() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        try ent.finanzas.prepararCategorias()
        try ent.finanzas.prepararCategorias(ambito: .family)
        let todas = try ent.finanzas.categorias()
        #expect(todas.filter { $0.scope == .family }.count == todas.filter { $0.scope == .personal }.count)
    }
}
