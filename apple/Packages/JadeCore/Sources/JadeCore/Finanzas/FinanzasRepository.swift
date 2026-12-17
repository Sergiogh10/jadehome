import Foundation
import SwiftData

public enum ErrorFinanzas: Error, Equatable {
    case importeNoValido
    case mismaCuenta
    case cuentaNoDisponible
}

/// Cuentas, categorías y movimientos. Todo lo que se crea aquí es del ámbito indicado (personal por defecto).
@MainActor
public final class FinanzasRepository: SyncWriter {

    // MARK: Cuentas

    @discardableResult
    public func crearCuenta(nombre: String, tipo: AccountType, saldoInicial: Money = .zero, entidad: String? = nil, ambito: ScopeKind = .personal, color: String? = nil, icono: String? = nil) throws -> FinAccount {
        // Una deuda se guarda en negativo: «lo que debo» siempre resta del patrimonio, lo escriba como lo escriba la persona.
        let inicial = tipo.esDeuda ? Money(cents: -abs(saldoInicial.cents)) : saldoInicial
        let c = FinAccount(ownerId: currentUserId, scope: ambito, name: nombre.trimmingCharacters(in: .whitespaces), type: tipo, openingBalance: inicial, now: now())
        c.institution = entidad?.isEmpty == false ? entidad : nil
        if let color { c.color = color }
        c.icon = icono ?? Self.icono(de: tipo)
        try insertar(c)
        try context.save()
        return c
    }

    public func guardar(_ c: FinAccount) throws { try tocar(c); try context.save() }

    public func archivar(_ c: FinAccount, _ archivada: Bool = true) throws { c.archived = archivada; try tocar(c); try context.save() }

    public func cuentas(incluirArchivadas: Bool = false) throws -> [FinAccount] {
        let todas = try context.fetch(FetchDescriptor<FinAccount>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt)]))
        return incluirArchivadas ? todas : todas.filter { !$0.archived }
    }

    /// Borra la cuenta y todos sus movimientos (también las transferencias que la tocan por el otro lado).
    public func borrar(cuenta c: FinAccount) throws {
        let id = c.id
        let movs = try context.fetch(FetchDescriptor<FinTransaction>(predicate: #Predicate { $0.deletedAt == nil && ($0.accountId == id || $0.transferAccountId == id) }))
        for m in movs { try borrar(m) }
        try borrar(c)
        try context.save()
    }

    static func icono(de tipo: AccountType) -> String {
        switch tipo {
        case .checking: "building.columns"
        case .cash: "banknote"
        case .savings: "bag.fill"
        case .investment, .fund: "chart.line.uptrend.xyaxis"
        case .deposit: "lock.rectangle"
        case .loan, .debt: "creditcard.trianglebadge.exclamationmark"
        case .other_asset: "square.stack.3d.up"
        }
    }

    // MARK: Categorías

    /// Crea las categorías de partida la primera vez (no vuelve a crearlas si ya hay alguna).
    public func prepararCategorias(ambito: ScopeKind = .personal) throws {
        let yo = currentUserId
        // Cada ámbito tiene sus propias categorías.
        let raw = ambito.rawValue
        let existentes = try context.fetchCount(FetchDescriptor<FinCategory>(predicate: #Predicate { $0.deletedAt == nil && $0.scopeRaw == raw }))
        guard existentes == 0 else { return }
        for (nombre, tipo, color, icono) in Self.categoriasBase {
            let c = FinCategory(ownerId: yo, scope: ambito, name: nombre, kind: tipo, color: color, icon: icono, isSystem: true, now: now())
            try insertar(c)
        }
        try context.save()
    }

    static let categoriasBase: [(String, CategoryKind, String, String)] = [
        ("Vivienda", .expense, "#B4CEDA", "house"), ("Supermercado", .expense, "#A8BDA9", "cart"), ("Restaurantes", .expense, "#F0B89E", "fork.knife"),
        ("Transporte", .expense, "#F2C85B", "car"), ("Suscripciones", .expense, "#E9BFCB", "repeat"), ("Salud", .expense, "#CDEB9B", "cross.case"),
        ("Ocio y cultura", .expense, "#E9BFCB", "theatermasks"), ("Ropa", .expense, "#E8DCC4", "tshirt"), ("Regalos", .expense, "#F0B89E", "gift"),
        ("Mascota", .expense, "#E9BFCB", "pawprint"), ("Otros gastos", .expense, "#E8DCC4", "ellipsis.circle"),
        ("Nómina", .income, "#CDEB9B", "briefcase"), ("Otros ingresos", .income, "#B4CEDA", "plus.circle"),
    ]

    @discardableResult
    public func crearCategoria(nombre: String, tipo: CategoryKind, padre: FinCategory? = nil, color: String = "#E8DCC4", icono: String = "tag", ambito: ScopeKind = .personal) throws -> FinCategory {
        let c = FinCategory(ownerId: currentUserId, scope: padre?.scope ?? ambito, name: nombre.trimmingCharacters(in: .whitespaces), kind: padre?.kind ?? tipo, parentId: padre?.id, color: padre?.color ?? color, icon: icono, now: now())
        try insertar(c)
        try context.save()
        return c
    }

    public func guardar(_ c: FinCategory) throws { try tocar(c); try context.save() }

    public func categorias() throws -> [FinCategory] {
        try context.fetch(FetchDescriptor<FinCategory>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt)]))
    }

    /// Borra la categoría; sus movimientos quedan «sin categoría» y sus subcategorías pasan a ser de primer nivel.
    public func borrar(categoria c: FinCategory) throws {
        let id = c.id
        for m in try context.fetch(FetchDescriptor<FinTransaction>(predicate: #Predicate { $0.categoryId == id && $0.deletedAt == nil })) { m.categoryId = nil; try tocar(m) }
        for s in try context.fetch(FetchDescriptor<FinCategory>(predicate: #Predicate { $0.parentId == id && $0.deletedAt == nil })) { s.parentId = nil; try tocar(s) }
        try borrar(c)
        try context.save()
    }

    // MARK: Movimientos

    /// Gasto o ingreso. El importe es siempre positivo (lo que se ve en el ticket).
    @discardableResult
    public func anotar(_ tipo: TransactionType, importe: Money, en cuenta: FinAccount, categoria: FinCategory? = nil, descripcion: String? = nil, notas: String? = nil, fecha: Date? = nil, pendiente: Bool = false) throws -> FinTransaction {
        guard importe.cents > 0 else { throw ErrorFinanzas.importeNoValido }
        guard tipo == .income || tipo == .expense else { throw ErrorFinanzas.importeNoValido }
        guard !cuenta.archived, cuenta.deletedAt == nil else { throw ErrorFinanzas.cuentaNoDisponible }
        let m = FinTransaction(ownerId: currentUserId, scope: cuenta.scope, accountId: cuenta.id, type: tipo, amount: importe, date: fecha ?? now(), now: now())
        m.categoryId = categoria?.id
        m.details = limpio(descripcion); m.notes = limpio(notas); m.isPending = pendiente
        try insertar(m)
        try context.save()
        return m
    }

    @discardableResult
    public func transferir(_ importe: Money, de origen: FinAccount, a destino: FinAccount, descripcion: String? = nil, fecha: Date? = nil) throws -> FinTransaction {
        guard importe.cents > 0 else { throw ErrorFinanzas.importeNoValido }
        guard origen.id != destino.id else { throw ErrorFinanzas.mismaCuenta }
        guard origen.scope == destino.scope, !origen.archived, !destino.archived else { throw ErrorFinanzas.cuentaNoDisponible }
        let m = FinTransaction(ownerId: currentUserId, scope: origen.scope, accountId: origen.id, type: .transfer, amount: importe, date: fecha ?? now(), now: now())
        m.transferAccountId = destino.id
        m.details = limpio(descripcion)
        try insertar(m)
        try context.save()
        return m
    }

    /// Deja la cuenta con el saldo real indicado creando un ajuste por la diferencia. Devuelve `nil` si ya cuadraba.
    @discardableResult
    public func ajustarSaldo(de cuenta: FinAccount, a saldoReal: Money, fecha: Date? = nil) throws -> FinTransaction? {
        let cid = cuenta.id
        let aportaciones = try context.fetch(FetchDescriptor<FamContribution>(predicate: #Predicate { $0.toAccountId == cid && $0.deletedAt == nil }))
        let actual = Finanzas.saldo(de: cuenta, movimientos: try movimientos(de: cuenta), aportaciones: aportaciones)
        let diferencia = saldoReal.cents - actual.cents
        guard diferencia != 0 else { return nil }
        let m = FinTransaction(ownerId: currentUserId, scope: cuenta.scope, accountId: cuenta.id, type: .adjustment, amount: Money(cents: abs(diferencia)), date: fecha ?? now(), now: now())
        m.adjustmentSign = diferencia > 0 ? "plus" : "minus"
        m.details = "Ajuste de saldo"
        try insertar(m)
        try context.save()
        return m
    }

    public func guardar(_ m: FinTransaction) throws { try tocar(m); try context.save() }
    public func borrar(movimiento m: FinTransaction) throws { try borrar(m); try context.save() }

    /// Movimientos que tocan la cuenta (también las transferencias recibidas), del más reciente al más antiguo.
    public func movimientos(de cuenta: FinAccount? = nil) throws -> [FinTransaction] {
        let todos = try context.fetch(FetchDescriptor<FinTransaction>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.date, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)]))
        guard let cuenta else { return todos }
        return todos.filter { $0.accountId == cuenta.id || $0.transferAccountId == cuenta.id }
    }

    private func limpio(_ s: String?) -> String? {
        let t = s?.trimmingCharacters(in: .whitespacesAndNewlines)
        return t?.isEmpty == false ? t : nil
    }
}
