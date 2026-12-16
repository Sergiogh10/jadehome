import Foundation
import SwiftData
import Testing
@testable import JadeCore

@MainActor
private func entorno() throws -> (fin: FinanzasRepository, plan: PlanFinanzasRepository, c: ModelContainer) {
    let c = try JadeSchema.container(inMemory: true)
    let yo = UUID.v7()
    return (FinanzasRepository(context: c.mainContext, currentUserId: yo), PlanFinanzasRepository(context: c.mainContext, currentUserId: yo), c)
}
private func dia(_ s: String) -> Date { DiaCalendario.fecha(s)! }

@MainActor
@Suite("Presupuestos")
struct PresupuestosTests {
    @Test("gasto del mes de la categoría y sus subcategorías; excedido y restante")
    func estado() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let (fin, plan) = (ent.fin, ent.plan)
        let super_ = try fin.crearCategoria(nombre: "Supermercado", tipo: .expense)
        let fruta = try fin.crearCategoria(nombre: "Fruta", tipo: .expense, padre: super_)
        let ocio = try fin.crearCategoria(nombre: "Ocio", tipo: .expense)
        let a = try fin.crearCuenta(nombre: "A", tipo: .checking)
        try fin.anotar(.expense, importe: Money(cents: 30_000), en: a, categoria: super_, fecha: dia("2026-12-02"))
        try fin.anotar(.expense, importe: Money(cents: 15_000), en: a, categoria: fruta, fecha: dia("2026-12-09"))
        try fin.anotar(.expense, importe: Money(cents: 99_000), en: a, categoria: ocio, fecha: dia("2026-12-09")) // otra categoría
        try fin.anotar(.expense, importe: Money(cents: 7_000), en: a, categoria: super_, fecha: dia("2026-11-30")) // otro mes
        let p = try plan.crearPresupuesto(categoria: super_, importe: Money(cents: 40_000), desde: dia("2026-12-01"))
        let e = Presupuestos.estado(p, movimientos: try fin.movimientos(), categorias: try fin.categorias(), en: dia("2026-12-16"))
        #expect(e.gastado.cents == 45_000 && e.excedido && e.restante.cents == -5_000 && e.fraccion == 1)
        // Un presupuesto por categoría: crear otro lo actualiza.
        let otra = try plan.crearPresupuesto(categoria: super_, importe: Money(cents: 60_000))
        let cuantos = try plan.presupuestos().count
        #expect(otra.id == p.id && cuantos == 1)
        #expect(Presupuestos.estado(otra, movimientos: try fin.movimientos(), categorias: try fin.categorias(), en: dia("2026-12-16")).excedido == false)
    }

    @Test("con arrastre se suma lo no gastado de los meses anteriores, pero no lo gastado de más")
    func arrastre() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let (fin, plan) = (ent.fin, ent.plan)
        let cat = try fin.crearCategoria(nombre: "Ocio", tipo: .expense)
        let a = try fin.crearCuenta(nombre: "A", tipo: .checking)
        try fin.anotar(.expense, importe: Money(cents: 6_000), en: a, categoria: cat, fecha: dia("2026-10-10")) // sobran 4.000
        try fin.anotar(.expense, importe: Money(cents: 15_000), en: a, categoria: cat, fecha: dia("2026-11-10")) // se pasa; no resta
        let p = try plan.crearPresupuesto(categoria: cat, importe: Money(cents: 10_000), rollover: true, desde: dia("2026-10-01"))
        let e = Presupuestos.estado(p, movimientos: try fin.movimientos(), categorias: try fin.categorias(), en: dia("2026-12-16"))
        #expect(e.presupuesto.cents == 10_000 + 4_000 + 0)
        #expect(e.gastado.cents == 0)
    }

    @Test("validaciones y días que quedan del mes")
    func varios() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let (fin, plan) = (ent.fin, ent.plan)
        let cat = try fin.crearCategoria(nombre: "X", tipo: .expense)
        #expect(throws: ErrorFinanzas.importeNoValido) { try plan.crearPresupuesto(categoria: cat, importe: .zero) }
        #expect(Presupuestos.diasRestantesDelMes(dia("2026-12-16")) == 16)
        #expect(Presupuestos.diasRestantesDelMes(dia("2026-12-31")) == 1)
    }
}

@MainActor
@Suite("Objetivos de ahorro")
struct ObjetivosTests {
    @Test("progreso, celebración al cumplirse una sola vez y vuelta a activo si se retira")
    func progreso() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let plan = ent.plan
        let g = try plan.crearObjetivo(nombre: "Bici", meta: Money(cents: 180_000))
        #expect(try plan.aportar(Money(cents: 100_000), a: g) == false)
        var p = try plan.progreso(g)
        #expect(p.ahorrado.cents == 100_000 && p.falta.cents == 80_000 && !p.cumplido && abs(p.fraccion - 0.5555) < 0.01)
        #expect(try plan.aportar(Money(cents: 80_000), a: g) == true) // se cumple
        #expect(g.status == .achieved && g.achievedAt != nil)
        #expect(try plan.aportar(Money(cents: 5_000), a: g) == false) // no se celebra otra vez
        #expect(try plan.aportar(Money(cents: -90_000), a: g) == false) // retirada: vuelve a estar en marcha
        #expect(g.status == .active && g.achievedAt == nil)
        p = try plan.progreso(g)
        #expect(p.ahorrado.cents == 95_000)
        #expect(throws: ErrorFinanzas.importeNoValido) { try plan.aportar(.zero, a: g) }
        #expect(throws: ErrorFinanzas.importeNoValido) { try plan.crearObjetivo(nombre: "x", meta: .zero) }
    }

    @Test("ritmo mensual para llegar a la fecha; borrar el objetivo borra sus aportaciones")
    func ritmoYBorrado() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let plan = ent.plan
        let g = try plan.crearObjetivo(nombre: "Viaje", meta: Money(cents: 120_000), fechaMeta: dia("2027-06-16"))
        try plan.aportar(Money(cents: 24_000), a: g, fecha: dia("2026-12-01"))
        let p = try plan.progreso(g)
        #expect(Objetivos.ritmoMensual(g, progreso: p, hoy: dia("2026-12-16"))?.cents == 16_000) // 96.000 / 6 meses
        #expect(Objetivos.ritmoMensual(g, progreso: p, hoy: dia("2027-07-01")) == nil)
        try plan.borrar(objetivo: g)
        let sobran = try plan.aportaciones().count, quedan = try plan.objetivos().count
        #expect(sobran == 0 && quedan == 0)
    }
}

@MainActor
@Suite("Movimientos recurrentes")
struct RecurrentesTests {
    @Test("crea los vencidos de las reglas automáticas, adelanta la fecha y no duplica al repetir")
    func aplicar() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let (fin, plan) = (ent.fin, ent.plan)
        let a = try fin.crearCuenta(nombre: "Nómina", tipo: .checking, saldoInicial: Money(cents: 100_000))
        let r = try plan.crearRegla(tipo: .expense, importe: Money(cents: 3_990), cuenta: a, descripcion: "Gimnasio", rrule: "FREQ=MONTHLY", primera: dia("2026-10-05"))
        #expect(try plan.aplicarVencidas(hasta: dia("2026-12-16")) == 3) // 5 oct, 5 nov y 5 dic
        #expect(r.nextDate == "2027-01-05")
        #expect(try plan.aplicarVencidas(hasta: dia("2026-12-16")) == 0)
        let movs = try fin.movimientos()
        #expect(movs.count == 3 && movs.allSatisfy { $0.recurringRuleId == r.id && $0.details == "Gimnasio" })
        #expect(Finanzas.saldo(de: a, movimientos: movs).cents == 100_000 - 3 * 3_990)
    }

    @Test("el id de la ocurrencia es determinista: la misma regla y fecha dan el mismo id; otra fecha, otro")
    func ids() {
        let r = UUID.v7()
        #expect(Recurrentes.idOcurrencia(regla: r, fecha: "2026-12-05") == Recurrentes.idOcurrencia(regla: r, fecha: "2026-12-05"))
        #expect(Recurrentes.idOcurrencia(regla: r, fecha: "2026-12-05") != Recurrentes.idOcurrencia(regla: r, fecha: "2027-01-05"))
        #expect(Recurrentes.idOcurrencia(regla: r, fecha: "2026-12-05") != Recurrentes.idOcurrencia(regla: UUID.v7(), fecha: "2026-12-05"))
    }

    @Test("si otro iPhone ya creó la ocurrencia, no se crea de nuevo")
    func otroDispositivo() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let (fin, plan, c) = (ent.fin, ent.plan, ent.c)
        let a = try fin.crearCuenta(nombre: "A", tipo: .checking)
        let r = try plan.crearRegla(tipo: .income, importe: Money(cents: 100_000), cuenta: a, rrule: "FREQ=MONTHLY", primera: dia("2026-12-01"))
        // «El otro iPhone» ya trajo por sync la ocurrencia del 1 de diciembre.
        let m = FinTransaction(id: Recurrentes.idOcurrencia(regla: r.id, fecha: "2026-12-01"), ownerId: r.ownerId, accountId: a.id, type: .income, amount: r.amount, date: dia("2026-12-01"))
        c.mainContext.insert(m); try c.mainContext.save()
        #expect(try plan.aplicarVencidas(hasta: dia("2026-12-16")) == 0)
        #expect(r.nextDate == "2027-01-01")
        #expect(try fin.movimientos().count == 1)
    }

    @Test("las no automáticas avisan; confirmar crea el movimiento y saltar solo adelanta; fecha final")
    func avisos() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let (fin, plan) = (ent.fin, ent.plan)
        let a = try fin.crearCuenta(nombre: "A", tipo: .checking)
        let b = try fin.crearCuenta(nombre: "B", tipo: .savings)
        let alquiler = try plan.crearRegla(tipo: .expense, importe: Money(cents: 95_000), cuenta: a, descripcion: "Alquiler", rrule: "FREQ=MONTHLY", primera: dia("2026-12-02"), automatica: false)
        let ahorro = try plan.crearRegla(tipo: .transfer, importe: Money(cents: 10_000), cuenta: a, destino: b, rrule: "FREQ=MONTHLY", primera: dia("2026-12-03"), automatica: false)
        #expect(try plan.aplicarVencidas(hasta: dia("2026-12-16")) == 0)
        #expect(try plan.avisosPendientes(hasta: dia("2026-12-16")).count == 2)
        let m = try #require(try plan.confirmar(alquiler))
        #expect(m.type == .expense && m.amountCents == 95_000 && alquiler.nextDate == "2027-01-02")
        try plan.saltar(ahorro)
        let total = try fin.movimientos().count
        #expect(ahorro.nextDate == "2027-01-03" && total == 1)
        #expect(try plan.avisosPendientes(hasta: dia("2026-12-16")).isEmpty)
        // Con fecha final no se pasa de ella.
        let corta = try plan.crearRegla(tipo: .expense, importe: Money(cents: 500), cuenta: a, rrule: "FREQ=DAILY", primera: dia("2026-12-10"), hasta: dia("2026-12-12"))
        #expect(try plan.aplicarVencidas(hasta: dia("2026-12-16")) == 3)
        #expect(!corta.activa)
    }

    @Test("validaciones: importe, rrule, transferencia")
    func validaciones() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let (fin, plan) = (ent.fin, ent.plan)
        let a = try fin.crearCuenta(nombre: "A", tipo: .checking)
        #expect(throws: ErrorFinanzas.importeNoValido) { try plan.crearRegla(tipo: .expense, importe: .zero, cuenta: a, rrule: "FREQ=MONTHLY", primera: .now) }
        #expect(throws: ErrorFinanzas.importeNoValido) { try plan.crearRegla(tipo: .expense, importe: Money(cents: 1), cuenta: a, rrule: "cada mes", primera: .now) }
        #expect(throws: ErrorFinanzas.mismaCuenta) { try plan.crearRegla(tipo: .transfer, importe: Money(cents: 1), cuenta: a, destino: a, rrule: "FREQ=MONTHLY", primera: .now) }
    }

    @Test("payload de sync de presupuesto, objetivo, aportación y regla")
    func payloads() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }; let (fin, plan) = (ent.fin, ent.plan)
        let cat = try fin.crearCategoria(nombre: "Ocio", tipo: .expense)
        let a = try fin.crearCuenta(nombre: "A", tipo: .checking)
        let p = try plan.crearPresupuesto(categoria: cat, importe: Money(cents: 15_000), rollover: true)
        let copiaP = FinBudget.blank(id: p.id, ownerId: p.ownerId, createdAt: .now); copiaP.applyPayload(p.syncPayload())
        #expect(copiaP.amountCents == 15_000 && copiaP.rollover && copiaP.categoryId == cat.id && copiaP.period == .monthly)
        let g = try plan.crearObjetivo(nombre: "Bici", meta: Money(cents: 180_000), fechaMeta: dia("2027-06-01"), cuenta: a)
        let copiaG = FinGoal.blank(id: g.id, ownerId: g.ownerId, createdAt: .now); copiaG.applyPayload(g.syncPayload())
        #expect(copiaG.name == "Bici" && copiaG.targetDate == "2027-06-01" && copiaG.linkedAccountId == a.id && copiaG.status == .active)
        try plan.aportar(Money(cents: -500), a: g)
        let ap = try #require(try plan.aportaciones().first)
        let copiaA = FinGoalContribution.blank(id: ap.id, ownerId: ap.ownerId, createdAt: .now); copiaA.applyPayload(ap.syncPayload())
        #expect(copiaA.amountCents == -500 && copiaA.goalId == g.id)
        let r = try plan.crearRegla(tipo: .expense, importe: Money(cents: 100), cuenta: a, categoria: cat, rrule: "FREQ=WEEKLY;BYDAY=MO", primera: dia("2026-12-21"), hasta: dia("2027-03-01"))
        let copiaR = FinRecurringRule.blank(id: r.id, ownerId: r.ownerId, createdAt: .now); copiaR.applyPayload(r.syncPayload())
        #expect(copiaR.rrule == "FREQ=WEEKLY;BYDAY=MO" && copiaR.endDate == "2027-03-01" && copiaR.categoryId == cat.id && copiaR.autoCreate)
    }
}
