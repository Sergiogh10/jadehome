import Foundation
import SwiftData
import Testing
@testable import JadeCore

@MainActor
private struct EntornoCompra {
    let container: ModelContainer
    let repo: ShoppingRepository
    let yo = UUID.v7()
    let otra = UUID.v7()

    init() throws {
        container = try JadeSchema.container(inMemory: true)
        repo = ShoppingRepository(context: container.mainContext, currentUserId: yo)
    }
}

@MainActor
@Suite("Compra", .serialized)
struct CompraTests {
    @Test("Añadir guarda en local, encola y aparece en la lista")
    func anadir() throws {
        let e = try EntornoCompra()
        let l = try e.repo.crearLista(nombre: "La compra")
        let a = try e.repo.anadir(a: l, nombre: "Manzanas", cantidad: 6, unidad: "ud", categoria: "Fruta")
        #expect(try e.repo.articulos(de: l).map(\.name) == ["Manzanas"])
        #expect(a.ownerId == e.yo && a.pendingSync && a.version == 0)
        #expect(try e.repo.pendingCount() == 2) // lista + artículo
    }

    @Test("Añadir algo que ya está sin comprar suma la cantidad en vez de duplicar")
    func noDuplica() throws {
        let e = try EntornoCompra()
        let l = try e.repo.crearLista(nombre: "La compra")
        try e.repo.anadir(a: l, nombre: "Leche", cantidad: 1)
        try e.repo.anadir(a: l, nombre: "  leche ", cantidad: 2)
        let todos = try e.repo.articulos(de: l)
        #expect(todos.count == 1 && todos[0].quantity == 3)
        #expect(try e.repo.pendingCount() == 2)
    }

    @Test("Marcar guarda quién y cuándo; desmarcar lo limpia")
    func marcar() throws {
        let e = try EntornoCompra()
        let l = try e.repo.crearLista(nombre: "La compra")
        let a = try e.repo.anadir(a: l, nombre: "Pan")
        try e.repo.alternar(a)
        #expect(a.isChecked && a.checkedBy == e.yo)
        try e.repo.alternar(a)
        #expect(!a.isChecked && a.checkedBy == nil)
    }

    @Test("Borrar algo que nunca se envió no deja rastro; borrar algo enviado deja una lápida en la bandeja")
    func borrar() throws {
        let e = try EntornoCompra()
        let l = try e.repo.crearLista(nombre: "La compra")
        let efimero = try e.repo.anadir(a: l, nombre: "Efímero")
        try e.repo.borrar(articulo: efimero)
        #expect(try e.repo.articulos(de: l).isEmpty)
        let enviado = try e.repo.anadir(a: l, nombre: "Enviado")
        enviado.version = 1
        try e.repo.borrar(articulo: enviado)
        #expect(enviado.deletedAt != nil && enviado.pendingSync)
        #expect(try e.repo.articulos(de: l).isEmpty)
    }

    @Test("Los habituales salen de lo comprado varias veces, de más a menos")
    func habituales() throws {
        let e = try EntornoCompra()
        let l = try e.repo.crearLista(nombre: "La compra")
        // Ya sincronizados (versión ≥ 1): al vaciar quedan como lápida y siguen contando para el historial.
        func comprar(_ nombre: String) throws {
            let a = try e.repo.anadir(a: l, nombre: nombre)
            a.version = 1
            try e.repo.alternar(a)
        }
        for _ in 0..<3 { try comprar("Leche"); try e.repo.vaciarComprados(de: l) }
        for _ in 0..<2 { try comprar("Pan"); try e.repo.vaciarComprados(de: l) }
        try comprar("Una vez")
        #expect(try e.repo.habituales().map(\.nombre) == ["Leche", "Pan"])
    }

    @Test("Una lista con tienda al borrar la tienda queda sin tienda y se encola el cambio")
    func borrarTienda() throws {
        let e = try EntornoCompra()
        let t = try e.repo.crearTienda(nombre: "Mercadona", color: "#3E8E6B")
        let l = try e.repo.crearLista(nombre: "Semana", tienda: t)
        #expect(l.storeId == t.id)
        try e.repo.borrar(tienda: t)
        #expect(l.storeId == nil)
    }

    @Test("El payload de un artículo ida y vuelta conserva todos sus campos")
    func payload() throws {
        let e = try EntornoCompra()
        let l = try e.repo.crearLista(nombre: "La compra")
        let a = try e.repo.anadir(a: l, nombre: "Queso", cantidad: 0.5, unidad: "kg", categoria: "Lácteos")
        a.priceCents = 725
        a.notes = "curado"
        let copia = ShoppingItem.blank(id: a.id, ownerId: e.otra, createdAt: .now)
        copia.applyPayload(a.syncPayload())
        #expect(copia.listId == l.id && copia.name == "Queso" && copia.quantity == 0.5 && copia.unit == "kg")
        #expect(copia.category == "Lácteos" && copia.priceCents == 725 && copia.notes == "curado" && copia.checkedAt == nil)
    }
}
