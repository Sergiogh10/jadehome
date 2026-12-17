import Foundation
import SwiftData
import Testing
@testable import JadeCore

private func dia(_ s: String) -> Date { DiaCalendario.fecha(s)! }

@MainActor
private func entorno() throws -> (fin: FinanzasRepository, sus: SuscripcionesRepository, c: ModelContainer) {
    let c = try JadeSchema.container(inMemory: true)
    let yo = UUID.v7()
    return (FinanzasRepository(context: c.mainContext, currentUserId: yo), SuscripcionesRepository(context: c.mainContext, currentUserId: yo), c)
}

@MainActor
@Suite("Valoraciones y patrimonio")
struct PatrimonioTests {
    @Test("una inversión vale lo último valorado; sin valoración, su saldo; una por día")
    func valoraciones() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let inv = try ent.fin.crearCuenta(nombre: "Fondo", tipo: .fund, saldoInicial: Money(cents: 100_000))
        let nom = try ent.fin.crearCuenta(nombre: "Nómina", tipo: .checking, saldoInicial: Money(cents: 50_000))
        try ent.sus.valorar(inv, valor: Money(cents: 120_000), fecha: dia("2026-10-15"))
        try ent.sus.valorar(inv, valor: Money(cents: 135_000), fecha: dia("2026-12-01"))
        try ent.sus.valorar(inv, valor: Money(cents: 136_000), fecha: dia("2026-12-01")) // sustituye
        let vs = try ent.sus.valoraciones(); #expect(vs.count == 2)
        let cuentas = try ent.fin.cuentas(); let movs = try ent.fin.movimientos()
        #expect(Finanzas.valor(de: inv, movimientos: movs, valoraciones: vs, hasta: "2026-09-30").cents == 100_000)
        #expect(Finanzas.valor(de: inv, movimientos: movs, valoraciones: vs, hasta: "2026-11-30").cents == 120_000)
        #expect(Finanzas.patrimonio(cuentas: cuentas, movimientos: movs, valoraciones: vs, hasta: "2026-12-16").cents == 136_000 + 50_000)
        #expect(throws: ErrorFinanzas.importeNoValido) { try ent.sus.valorar(inv, valor: Money(cents: -1)) }
    }

    @Test("evolución mensual: un punto por mes, el actual cortado en hoy")
    func evolucion() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let a = try ent.fin.crearCuenta(nombre: "A", tipo: .checking, saldoInicial: Money(cents: 10_000))
        try ent.fin.anotar(.income, importe: Money(cents: 5_000), en: a, categoria: nil, fecha: dia("2026-11-10"))
        try ent.fin.anotar(.expense, importe: Money(cents: 2_000), en: a, categoria: nil, fecha: dia("2026-12-10"))
        try ent.fin.anotar(.expense, importe: Money(cents: 9_999), en: a, categoria: nil, fecha: dia("2026-12-20")) // futuro: no cuenta aún
        let p = Finanzas.evolucionPatrimonio(cuentas: try ent.fin.cuentas(), movimientos: try ent.fin.movimientos(), valoraciones: [], meses: 3, hoy: dia("2026-12-16"))
        #expect(p.map(\.mes) == ["2026-10", "2026-11", "2026-12"])
        #expect(p.map(\.valor.cents) == [10_000, 15_000, 13_000])
        let im = Finanzas.ingresosGastosPorMes(movimientos: try ent.fin.movimientos(), meses: 2, hoy: dia("2026-12-16"))
        #expect(im.first?.ingresos.cents == 5_000)
    }
}

@MainActor
@Suite("Suscripciones")
struct SuscripcionesTests {
    @Test("coste mensual por ciclo y totales; las pausadas y canceladas no suman")
    func costes() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let netflix = try ent.sus.crear(nombre: "Netflix", importe: Money(cents: 1_299), ciclo: .monthly, proximaRenovacion: dia("2027-01-10"))
        let seguro = try ent.sus.crear(nombre: "Seguro", importe: Money(cents: 12_000), ciclo: .yearly, proximaRenovacion: dia("2027-03-01"))
        let trim = try ent.sus.crear(nombre: "Revista", importe: Money(cents: 3_000), ciclo: .quarterly, proximaRenovacion: dia("2027-02-01"))
        let sem = try ent.sus.crear(nombre: "Pádel", importe: Money(cents: 1_200), ciclo: .weekly, proximaRenovacion: dia("2026-12-20"))
        #expect(Suscripciones.mensual(netflix).cents == 1_299 && Suscripciones.mensual(seguro).cents == 1_000 && Suscripciones.mensual(trim).cents == 1_000 && Suscripciones.mensual(sem).cents == 5_200)
        let todas = try ent.sus.suscripciones()
        #expect(Suscripciones.totalMensual(todas).cents == 1_299 + 1_000 + 1_000 + 5_200)
        try ent.sus.cambiarEstado(sem, a: .paused); try ent.sus.cambiarEstado(trim, a: .cancelled)
        #expect(Suscripciones.totalMensual(try ent.sus.suscripciones()).cents == 2_299)
        #expect(Suscripciones.totalAnual(try ent.sus.suscripciones()).cents == 2_299 * 12)
    }

    @Test("avisos dentro del margen; las pruebas avisan de su fin; renovar avanza y convierte la prueba")
    func avisos() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let a = try ent.sus.crear(nombre: "A", importe: Money(cents: 500), ciclo: .monthly, proximaRenovacion: dia("2026-12-18")) // en 2 días
        _ = try ent.sus.crear(nombre: "B", importe: Money(cents: 500), ciclo: .monthly, proximaRenovacion: dia("2026-12-30"))
        let t = try ent.sus.crear(nombre: "Prueba", importe: Money(cents: 999), ciclo: .monthly, proximaRenovacion: dia("2027-01-20"), prueba: dia("2026-12-17"))
        #expect(t.status == .trial)
        let av = Suscripciones.avisos(try ent.sus.suscripciones(), hoy: dia("2026-12-16"))
        #expect(Set(av.map(\.name)) == ["A", "Prueba"])
        try ent.sus.renovar(a)
        #expect(a.nextRenewal == "2027-01-18")
        try ent.sus.renovar(t)
        #expect(t.status == .active && t.trialEndsOn == nil)
    }

    @Test("cambiar el precio deja historial, no duplica si no cambia, y se detecta la subida; borrar limpia el historial")
    func precios() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let s = try ent.sus.crear(nombre: "Spotify", importe: Money(cents: 1_099), ciclo: .monthly, proximaRenovacion: dia("2027-01-01"))
        try ent.sus.cambiarPrecio(s, a: Money(cents: 1_099))
        #expect(try ent.sus.historial(de: s).count == 1 && Suscripciones.ultimoCambio(try ent.sus.historial(de: s)) == nil)
        try ent.sus.cambiarPrecio(s, a: Money(cents: 1_299)) // el mismo día del alta
        let h = try ent.sus.historial(de: s)
        let cambio = try #require(Suscripciones.ultimoCambio(h))
        #expect(h.count == 2 && cambio.antes.cents == 1_099 && cambio.ahora.cents == 1_299 && s.amountCents == 1_299)
        try ent.sus.eliminar(s)
        let quedan = try ent.c.mainContext.fetch(FetchDescriptor<SubscriptionPrice>(predicate: #Predicate { $0.deletedAt == nil })).count
        #expect(try ent.sus.suscripciones().isEmpty && quedan == 0)
    }

    @Test("validaciones y payloads de sync")
    func payloads() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        #expect(throws: ErrorFinanzas.importeNoValido) { try ent.sus.crear(nombre: " ", importe: Money(cents: 1), ciclo: .monthly, proximaRenovacion: .now) }
        let c = try ent.fin.crearCuenta(nombre: "A", tipo: .checking)
        #expect(throws: ErrorFinanzas.cuentaNoDisponible) { try ent.sus.crear(nombre: "X", importe: Money(cents: 1), ciclo: .monthly, proximaRenovacion: .now, ambito: .family, cuenta: c) }
        let s = try ent.sus.crear(nombre: "Disney+", importe: Money(cents: 899), ciclo: .yearly, proximaRenovacion: dia("2027-05-05"), cuenta: c)
        s.manageUrl = "https://example.com/cuenta"; s.notes = "Plan familiar"
        let copia = Subscription.blank(id: s.id, ownerId: s.ownerId, createdAt: .now); copia.applyPayload(s.syncPayload())
        #expect(copia.name == "Disney+" && copia.cycle == .yearly && copia.paymentAccountId == c.id && copia.manageUrl == "https://example.com/cuenta" && copia.notes == "Plan familiar" && copia.remindDaysBefore == 3)
        let v = try ent.sus.valorar(c, valor: Money(cents: 777), fecha: dia("2026-12-01"))
        let cv = FinValuation.blank(id: v.id, ownerId: v.ownerId, createdAt: .now); cv.applyPayload(v.syncPayload())
        #expect(cv.valueCents == 777 && cv.date == "2026-12-01" && cv.accountId == c.id)
        let p = try #require(try ent.sus.historial(de: s).first)
        let cp = SubscriptionPrice.blank(id: p.id, ownerId: p.ownerId, createdAt: .now); cp.applyPayload(p.syncPayload())
        #expect(cp.amountCents == 899 && cp.subscriptionId == s.id)
    }
}

@MainActor
@Suite("Avisos de renovación, reparto y vista anual")
struct AvisosSuscripcionTests {
    @Test("aviso N días antes a las 10:00, texto genérico; pausadas fuera; el id cambia al renovar")
    func recordatorios() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let s = try ent.sus.crear(nombre: "Netflix", importe: Money(cents: 1_299), ciclo: .monthly, proximaRenovacion: dia("2027-01-10"))
        let p = try ent.sus.crear(nombre: "Otra", importe: Money(cents: 100), ciclo: .monthly, proximaRenovacion: dia("2027-01-10"))
        try ent.sus.cambiarEstado(p, a: .paused)
        let r = Suscripciones.recordatorios(try ent.sus.suscripciones(), titulo: "T", cuerpo: "C")
        #expect(r.count == 1 && r[0].title == "T" && r[0].body == "C")
        let c = Calendar.jade.dateComponents([.day, .month, .hour], from: r[0].fireDate)
        #expect(c.day == 7 && c.month == 1 && c.hour == 10)
        try ent.sus.renovar(s)
        #expect(Suscripciones.recordatorios(try ent.sus.suscripciones(), titulo: "T", cuerpo: "C").first?.id != r[0].id)
    }

    @Test("el reparto ordena de mayor a menor y suma uno")
    func reparto() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        _ = try ent.sus.crear(nombre: "Poco", importe: Money(cents: 100), ciclo: .monthly, proximaRenovacion: dia("2027-01-10"))
        _ = try ent.sus.crear(nombre: "Mucho", importe: Money(cents: 300), ciclo: .monthly, proximaRenovacion: dia("2027-01-10"))
        let r = Suscripciones.reparto(try ent.sus.suscripciones())
        #expect(r.map(\.suscripcion.name) == ["Mucho", "Poco"] && abs(r.map(\.fraccion).reduce(0, +) - 1) < 0.0001)
        #expect(Suscripciones.reparto([]).isEmpty)
    }

    @Test("vista anual: desde el primer año con datos hasta hoy")
    func anual() throws {
        let ent = try entorno(); defer { withExtendedLifetime(ent) {} }
        let a = try ent.fin.crearCuenta(nombre: "A", tipo: .checking, saldoInicial: Money(cents: 1_000))
        try ent.fin.anotar(.income, importe: Money(cents: 500), en: a, categoria: nil, fecha: dia("2025-03-01"))
        try ent.fin.anotar(.income, importe: Money(cents: 200), en: a, categoria: nil, fecha: dia("2026-02-01"))
        let p = Finanzas.evolucionAnual(cuentas: try ent.fin.cuentas(), movimientos: try ent.fin.movimientos(), valoraciones: [], hoy: dia("2026-12-17"))
        #expect(p.map(\.mes) == ["2025", "2026"] && p.map(\.valor.cents) == [1_500, 1_700])
    }
}
