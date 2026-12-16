import Foundation
import SwiftData
import Testing
@testable import JadeCore

@MainActor
private func entorno() throws -> (repo: FinanzasRepository, contenedor: ModelContainer, yo: UUID) {
    let contenedor = try JadeSchema.container(inMemory: true)
    let yo = UUID.v7()
    return (FinanzasRepository(context: contenedor.mainContext, currentUserId: yo), contenedor, yo)
}
private func dia(_ s: String) -> Date { DiaCalendario.fecha(s)! }

@MainActor
@Suite("Finanzas: cuentas y saldos")
struct FinanzasSaldoTests {
    @Test("el saldo es saldo inicial + movimientos; transferencias mueven sin crear dinero")
    func saldos() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let repo = ent.repo
        let nomina = try repo.crearCuenta(nombre: "Nómina", tipo: .checking, saldoInicial: Money(cents: 100_000))
        let ahorro = try repo.crearCuenta(nombre: "Ahorro", tipo: .savings, saldoInicial: Money(cents: 50_000))
        try repo.anotar(.income, importe: Money(cents: 200_000), en: nomina, fecha: dia("2026-12-01"))
        try repo.anotar(.expense, importe: Money(cents: 4_590), en: nomina, fecha: dia("2026-12-05"))
        try repo.transferir(Money(cents: 30_000), de: nomina, a: ahorro, fecha: dia("2026-12-06"))
        let movs = try repo.movimientos()
        #expect(Finanzas.saldo(de: nomina, movimientos: movs).cents == 100_000 + 200_000 - 4_590 - 30_000)
        #expect(Finanzas.saldo(de: ahorro, movimientos: movs).cents == 80_000)
        let total = Finanzas.patrimonio(cuentas: try repo.cuentas(), movimientos: movs).cents
        #expect(total == 150_000 + 200_000 - 4_590) // la transferencia no cambia el total
    }

    @Test("las deudas se guardan en negativo y restan del patrimonio")
    func deudas() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let repo = ent.repo
        let cuenta = try repo.crearCuenta(nombre: "Cuenta", tipo: .checking, saldoInicial: Money(cents: 500_000))
        let prestamo = try repo.crearCuenta(nombre: "Préstamo coche", tipo: .loan, saldoInicial: Money(cents: 100_000)) // el usuario escribe «1.000»
        #expect(prestamo.openingBalanceCents == -100_000)
        #expect(prestamo.isLiability)
        // Pagar una cuota (transferencia a la deuda) reduce lo que se debe.
        try repo.transferir(Money(cents: 25_000), de: cuenta, a: prestamo)
        let movs = try repo.movimientos()
        #expect(Finanzas.saldo(de: prestamo, movimientos: movs).cents == -75_000)
        #expect(Finanzas.patrimonio(cuentas: try repo.cuentas(), movimientos: movs).cents == 475_000 - 75_000)
    }

    @Test("un ajuste cuadra el saldo con la realidad, hacia arriba o hacia abajo, y no hace nada si ya cuadra")
    func ajustes() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let repo = ent.repo
        let cuenta = try repo.crearCuenta(nombre: "Cartera", tipo: .cash, saldoInicial: Money(cents: 12_000))
        let sube = try repo.ajustarSaldo(de: cuenta, a: Money(cents: 15_000))
        #expect(sube?.adjustmentSign == "plus")
        #expect(Finanzas.saldo(de: cuenta, movimientos: try repo.movimientos()).cents == 15_000)
        try repo.ajustarSaldo(de: cuenta, a: Money(cents: 9_000))
        #expect(Finanzas.saldo(de: cuenta, movimientos: try repo.movimientos()).cents == 9_000)
        #expect(try repo.ajustarSaldo(de: cuenta, a: Money(cents: 9_000)) == nil)
    }

    @Test("pendientes no cuentan; cuentas archivadas no suman ni admiten movimientos; el saldo a una fecha ignora lo posterior")
    func pendientesArchivadasYFechas() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let repo = ent.repo
        let a = try repo.crearCuenta(nombre: "A", tipo: .checking, saldoInicial: Money(cents: 1_000))
        try repo.anotar(.expense, importe: Money(cents: 300), en: a, fecha: dia("2026-12-10"), pendiente: true)
        try repo.anotar(.income, importe: Money(cents: 500), en: a, fecha: dia("2026-12-20"))
        let movs = try repo.movimientos()
        #expect(Finanzas.saldo(de: a, movimientos: movs).cents == 1_500)
        #expect(Finanzas.saldo(de: a, movimientos: movs, hasta: "2026-12-15").cents == 1_000)
        try repo.archivar(a)
        #expect(Finanzas.patrimonio(cuentas: try repo.cuentas(incluirArchivadas: true), movimientos: movs).cents == 0)
        #expect(throws: ErrorFinanzas.cuentaNoDisponible) { try repo.anotar(.expense, importe: Money(cents: 1), en: a) }
    }

    @Test("validaciones: importe cero, misma cuenta, ámbitos distintos")
    func validaciones() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let repo = ent.repo
        let a = try repo.crearCuenta(nombre: "A", tipo: .checking)
        let b = try repo.crearCuenta(nombre: "B", tipo: .checking)
        let comun = try repo.crearCuenta(nombre: "Común", tipo: .checking, ambito: .family)
        #expect(throws: ErrorFinanzas.importeNoValido) { try repo.anotar(.expense, importe: .zero, en: a) }
        #expect(throws: ErrorFinanzas.importeNoValido) { try repo.anotar(.transfer, importe: Money(cents: 5), en: a) }
        #expect(throws: ErrorFinanzas.mismaCuenta) { try repo.transferir(Money(cents: 5), de: a, a: a) }
        #expect(throws: ErrorFinanzas.cuentaNoDisponible) { try repo.transferir(Money(cents: 5), de: a, a: comun) }
        _ = b
    }

    @Test("los movimientos de una cuenta incluyen las transferencias recibidas; borrar la cuenta borra los dos lados")
    func movimientosYBorrado() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let repo = ent.repo
        let a = try repo.crearCuenta(nombre: "A", tipo: .checking, saldoInicial: Money(cents: 10_000))
        let b = try repo.crearCuenta(nombre: "B", tipo: .savings)
        try repo.transferir(Money(cents: 1_000), de: a, a: b)
        #expect(try repo.movimientos(de: b).count == 1)
        try repo.borrar(cuenta: b)
        #expect(try repo.movimientos().isEmpty)
        #expect(Finanzas.saldo(de: a, movimientos: try repo.movimientos()).cents == 10_000)
    }
}

@MainActor
@Suite("Finanzas: resumen y categorías")
struct FinanzasResumenTests {
    @Test("el resumen del mes separa ingresos, gastos y aportaciones, y ignora transferencias y ajustes")
    func resumen() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let repo = ent.repo
        let a = try repo.crearCuenta(nombre: "A", tipo: .checking, saldoInicial: Money(cents: 1_000_000))
        let b = try repo.crearCuenta(nombre: "B", tipo: .savings)
        try repo.anotar(.income, importe: Money(cents: 318_000), en: a, fecha: dia("2026-12-01"))
        try repo.anotar(.expense, importe: Money(cents: 194_000), en: a, fecha: dia("2026-12-03"))
        try repo.anotar(.expense, importe: Money(cents: 9_900), en: a, fecha: dia("2026-11-30")) // otro mes
        try repo.transferir(Money(cents: 50_000), de: a, a: b, fecha: dia("2026-12-04"))
        try repo.ajustarSaldo(de: a, a: Money(cents: 0), fecha: dia("2026-12-05"))
        let r = Finanzas.resumen(movimientos: try repo.movimientos(), mes: "2026-12")
        #expect(r.ingresos.cents == 318_000)
        #expect(r.gastos.cents == 194_000)
        #expect(r.ahorro.cents == 124_000)
    }

    @Test("categorías de partida una sola vez; el gasto por categoría suma las subcategorías en su padre")
    func categorias() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let repo = ent.repo
        try repo.prepararCategorias()
        try repo.prepararCategorias()
        let todas = try repo.categorias()
        #expect(todas.count == FinanzasRepository.categoriasBase.count)
        let super_ = try #require(todas.first { $0.name == "Supermercado" })
        let fruta = try repo.crearCategoria(nombre: "Fruta", tipo: .expense, padre: super_)
        #expect(fruta.kind == super_.kind && fruta.color == super_.color)
        let a = try repo.crearCuenta(nombre: "A", tipo: .checking)
        try repo.anotar(.expense, importe: Money(cents: 3_000), en: a, categoria: super_, fecha: dia("2026-12-02"))
        try repo.anotar(.expense, importe: Money(cents: 1_500), en: a, categoria: fruta, fecha: dia("2026-12-03"))
        try repo.anotar(.expense, importe: Money(cents: 700), en: a, fecha: dia("2026-12-04"))
        let g = Finanzas.gastoPorCategoria(movimientos: try repo.movimientos(), categorias: try repo.categorias(), mes: "2026-12")
        #expect(g.first?.nombre == "Supermercado" && g.first?.total.cents == 4_500)
        #expect(g.contains { $0.nombre == "Sin categoría" && $0.total.cents == 700 })
    }

    @Test("borrar una categoría deja sus movimientos sin categoría y sube sus subcategorías")
    func borrarCategoria() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let repo = ent.repo
        let padre = try repo.crearCategoria(nombre: "Padre", tipo: .expense)
        let hija = try repo.crearCategoria(nombre: "Hija", tipo: .expense, padre: padre)
        let a = try repo.crearCuenta(nombre: "A", tipo: .checking)
        let m = try repo.anotar(.expense, importe: Money(cents: 100), en: a, categoria: padre)
        try repo.borrar(categoria: padre)
        #expect(m.categoryId == nil)
        #expect(hija.parentId == nil)
        #expect(try repo.categorias().map(\.name) == ["Hija"])
    }

    @Test("sync: cuenta, categoría y movimiento viajan completos en su payload")
    func payload() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let repo = ent.repo
        let a = try repo.crearCuenta(nombre: "Nómina", tipo: .checking, saldoInicial: Money(cents: 411_015), entidad: "Mi banco")
        let cat = try repo.crearCategoria(nombre: "Café", tipo: .expense)
        let m = try repo.anotar(.expense, importe: Money(cents: 250), en: a, categoria: cat, descripcion: "Café")
        let copia = FinTransaction.blank(id: m.id, ownerId: m.ownerId, createdAt: .now)
        copia.applyPayload(m.syncPayload())
        #expect(copia.amountCents == 250 && copia.accountId == a.id && copia.categoryId == cat.id && copia.details == "Café" && copia.scopeRaw == "personal")
        let cuenta = FinAccount.blank(id: a.id, ownerId: a.ownerId, createdAt: .now)
        cuenta.applyPayload(a.syncPayload())
        #expect(cuenta.openingBalanceCents == 411_015 && cuenta.institution == "Mi banco" && cuenta.type == .checking)
        #expect(a.syncPayload()["scope"]?.stringValue == "personal")
    }
}
