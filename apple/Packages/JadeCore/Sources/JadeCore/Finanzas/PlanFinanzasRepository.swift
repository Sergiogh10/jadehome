import Foundation
import SwiftData

/// Presupuestos, objetivos de ahorro y movimientos recurrentes.
@MainActor
public final class PlanFinanzasRepository: SyncWriter {

    // MARK: Presupuestos

    @discardableResult
    public func crearPresupuesto(categoria: FinCategory, importe: Money, periodo: BudgetPeriod = .monthly, rollover: Bool = false, desde: Date? = nil) throws -> FinBudget {
        guard importe.cents > 0 else { throw ErrorFinanzas.importeNoValido }
        // Un presupuesto por categoría y periodo: si ya hay uno, se actualiza en vez de duplicar.
        if let existente = try presupuestos().first(where: { $0.categoryId == categoria.id && $0.period == periodo }) {
            existente.amount = importe; existente.rollover = rollover
            try tocar(existente); try context.save()
            return existente
        }
        let inicio = Calendar.jade.dateInterval(of: periodo == .monthly ? .month : .year, for: desde ?? now())?.start ?? now()
        let p = FinBudget(ownerId: currentUserId, scope: categoria.scope, categoryId: categoria.id, period: periodo, amount: importe, startsOn: inicio, rollover: rollover, now: now())
        try insertar(p)
        try context.save()
        return p
    }

    public func guardar(_ p: FinBudget) throws { try tocar(p); try context.save() }
    public func borrar(presupuesto p: FinBudget) throws { try borrar(p); try context.save() }

    public func presupuestos() throws -> [FinBudget] {
        try context.fetch(FetchDescriptor<FinBudget>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt)]))
    }

    // MARK: Objetivos

    @discardableResult
    public func crearObjetivo(nombre: String, meta: Money, fechaMeta: Date? = nil, icono: String = "star", color: String = "#CDEB9B", cuenta: FinAccount? = nil, ambito: ScopeKind = .personal) throws -> FinGoal {
        guard meta.cents > 0 else { throw ErrorFinanzas.importeNoValido }
        let g = FinGoal(ownerId: currentUserId, scope: cuenta?.scope ?? ambito, name: nombre.trimmingCharacters(in: .whitespaces), target: meta, now: now())
        g.targetDate = fechaMeta.map(DiaCalendario.texto); g.icon = icono; g.color = color; g.linkedAccountId = cuenta?.id
        try insertar(g)
        try context.save()
        return g
    }

    public func guardar(_ g: FinGoal) throws { try tocar(g); try context.save() }

    public func archivar(_ g: FinGoal, _ archivado: Bool = true) throws {
        g.status = archivado ? .archived : (try progreso(g).cumplido ? .achieved : .active)
        try tocar(g); try context.save()
    }

    public func borrar(objetivo g: FinGoal) throws {
        let id = g.id
        for a in try context.fetch(FetchDescriptor<FinGoalContribution>(predicate: #Predicate { $0.goalId == id && $0.deletedAt == nil })) { try borrar(a) }
        try borrar(g)
        try context.save()
    }

    public func objetivos(incluirArchivados: Bool = false) throws -> [FinGoal] {
        let todos = try context.fetch(FetchDescriptor<FinGoal>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt)]))
        return incluirArchivados ? todos : todos.filter { $0.status != .archived }
    }

    public func aportaciones(de g: FinGoal? = nil) throws -> [FinGoalContribution] {
        let todas = try context.fetch(FetchDescriptor<FinGoalContribution>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.date, order: .reverse)]))
        guard let g else { return todas }
        return todas.filter { $0.goalId == g.id }
    }

    public func progreso(_ g: FinGoal) throws -> Objetivos.Progreso { Objetivos.progreso(g, aportaciones: try aportaciones(de: g)) }

    /// Aporta (importe positivo) o retira (negativo). Devuelve `true` si con esta aportación se acaba de cumplir la meta (hay celebración).
    @discardableResult
    public func aportar(_ importe: Money, a g: FinGoal, fecha: Date? = nil) throws -> Bool {
        guard importe.cents != 0 else { throw ErrorFinanzas.importeNoValido }
        let a = FinGoalContribution(ownerId: currentUserId, scope: g.scope, goalId: g.id, amount: importe, date: fecha ?? now(), now: now())
        try insertar(a)
        let p = Objetivos.progreso(g, aportaciones: try aportaciones(de: g) + [])
        var celebrar = false
        if p.cumplido, g.status == .active { g.status = .achieved; g.achievedAt = now(); try tocar(g); celebrar = true }
        else if !p.cumplido, g.status == .achieved { g.status = .active; g.achievedAt = nil; try tocar(g) } // se retiró dinero: vuelve a estar en marcha
        try context.save()
        return celebrar
    }

    public func borrar(aportacion a: FinGoalContribution, de g: FinGoal) throws {
        try borrar(a)
        try context.save()
        let p = try progreso(g)
        if g.status == .achieved, !p.cumplido { g.status = .active; g.achievedAt = nil; try tocar(g); try context.save() }
    }

    // MARK: Recurrentes

    @discardableResult
    public func crearRegla(tipo: RecurringType, importe: Money, cuenta: FinAccount, destino: FinAccount? = nil, categoria: FinCategory? = nil, descripcion: String? = nil, rrule: String, primera: Date, automatica: Bool = true, hasta: Date? = nil) throws -> FinRecurringRule {
        guard importe.cents > 0, Recurrencia(rrule) != nil else { throw ErrorFinanzas.importeNoValido }
        if tipo == .transfer {
            guard let destino, destino.id != cuenta.id else { throw ErrorFinanzas.mismaCuenta }
            guard destino.scope == cuenta.scope else { throw ErrorFinanzas.cuentaNoDisponible }
        }
        let r = FinRecurringRule(ownerId: currentUserId, scope: cuenta.scope, accountId: cuenta.id, type: tipo, amount: importe, rrule: rrule, nextDate: primera, autoCreate: automatica, now: now())
        r.transferAccountId = tipo == .transfer ? destino?.id : nil
        r.categoryId = tipo == .transfer ? nil : categoria?.id
        r.details = descripcion?.trimmingCharacters(in: .whitespaces).isEmpty == false ? descripcion : nil
        r.endDate = hasta.map(DiaCalendario.texto)
        try insertar(r)
        try context.save()
        return r
    }

    public func guardar(_ r: FinRecurringRule) throws { try tocar(r); try context.save() }
    public func borrar(regla r: FinRecurringRule) throws { try borrar(r); try context.save() }

    public func reglas() throws -> [FinRecurringRule] {
        try context.fetch(FetchDescriptor<FinRecurringRule>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.nextDate)]))
    }

    /// Crea los movimientos vencidos de las reglas automáticas (hasta `hoy`, incluido) y adelanta su próxima fecha.
    /// Idempotente: el id de cada movimiento sale de la regla y la fecha, así que repetirlo —o hacerlo en los dos iPhone— no duplica.
    /// Devuelve cuántos movimientos ha creado.
    @discardableResult
    public func aplicarVencidas(hasta hoy: Date? = nil) throws -> Int {
        let limite = hoy ?? now()
        var creados = 0
        for r in try reglas() where r.autoCreate && r.activa {
            let fechas = Recurrentes.vencimientos(de: r, hasta: limite)
            guard !fechas.isEmpty else { continue }
            for f in fechas where try !existeMovimiento(Recurrentes.idOcurrencia(regla: r.id, fecha: f)) {
                try crearOcurrencia(r, fecha: f); creados += 1
            }
            try adelantar(r, tras: fechas.last!)
        }
        try context.save()
        return creados
    }

    /// Reglas no automáticas con la fecha ya cumplida: la app avisa y la persona confirma o salta.
    public func avisosPendientes(hasta hoy: Date? = nil) throws -> [FinRecurringRule] {
        let t = DiaCalendario.texto(hoy ?? now())
        return try reglas().filter { !$0.autoCreate && $0.activa && $0.nextDate <= t }
    }

    @discardableResult
    public func confirmar(_ r: FinRecurringRule) throws -> FinTransaction? {
        let fecha = r.nextDate
        let m = try existeMovimiento(Recurrentes.idOcurrencia(regla: r.id, fecha: fecha)) ? nil : try crearOcurrencia(r, fecha: fecha)
        try adelantar(r, tras: fecha)
        try context.save()
        return m
    }

    public func saltar(_ r: FinRecurringRule) throws { try adelantar(r, tras: r.nextDate); try context.save() }

    @discardableResult
    private func crearOcurrencia(_ r: FinRecurringRule, fecha: String) throws -> FinTransaction {
        let tipo: TransactionType = r.type == .income ? .income : (r.type == .expense ? .expense : .transfer)
        let m = FinTransaction(id: Recurrentes.idOcurrencia(regla: r.id, fecha: fecha), ownerId: currentUserId, scope: r.scope, accountId: r.accountId, type: tipo, amount: r.amount, date: DiaCalendario.fecha(fecha) ?? now(), now: now())
        m.categoryId = r.categoryId; m.transferAccountId = r.transferAccountId; m.details = r.details; m.recurringRuleId = r.id
        try insertar(m)
        return m
    }

    private func adelantar(_ r: FinRecurringRule, tras fecha: String) throws {
        guard let rec = Recurrencia(r.rrule), let d = DiaCalendario.fecha(fecha) else { return }
        r.nextDate = DiaCalendario.texto(rec.siguiente(tras: d, hoy: d))
        try tocar(r)
    }

    private func existeMovimiento(_ id: UUID) throws -> Bool {
        try context.fetchCount(FetchDescriptor<FinTransaction>(predicate: #Predicate { $0.id == id })) > 0
    }
}
