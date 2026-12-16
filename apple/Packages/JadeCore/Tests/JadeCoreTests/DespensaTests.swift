import Foundation
import SwiftData
import Testing
@testable import JadeCore

@MainActor
private struct EntornoDespensa {
    let container: ModelContainer
    let despensa: PantryRepository
    let compra: ShoppingRepository
    let yo = UUID.v7()
    init() throws {
        container = try JadeSchema.container(inMemory: true)
        despensa = PantryRepository(context: container.mainContext, currentUserId: yo)
        compra = ShoppingRepository(context: container.mainContext, currentUserId: yo)
    }
}

@MainActor
@Suite("Despensa", .serialized)
struct DespensaTests {
    @Test("Las ubicaciones de partida se crean una sola vez")
    func ubicaciones() throws {
        let e = try EntornoDespensa()
        try e.despensa.prepararUbicaciones()
        try e.despensa.prepararUbicaciones()
        #expect(try e.despensa.ubicaciones().map(\.name) == ["Despensa", "Frigorífico", "Congelador", "Limpieza", "Higiene", "Jade"])
    }

    @Test("Seguimiento exacto: ajustar nunca baja de cero y deja un movimiento por cambio")
    func exacto() throws {
        let e = try EntornoDespensa()
        try e.despensa.prepararUbicaciones()
        let u = try e.despensa.ubicaciones()[0]
        let p = try e.compra.crearProducto(nombre: "Pasta", unidad: "kg")
        p.tracking = .exact
        let a = try e.despensa.guardar(producto: p, en: u, cantidad: 3)
        try e.despensa.ajustar(a, delta: -1)
        #expect(a.quantity == 2)
        try e.despensa.ajustar(a, delta: -10)
        #expect(a.quantity == 0 && a.isOut)
        try e.despensa.ajustar(a, delta: -1) // ya en cero: no hace nada
        #expect(try e.despensa.historial(de: a).map(\.delta).sorted() == [-2, -1, 3])
    }

    @Test("Seguimiento simple: el nivel «agotado» cuenta como agotado y se encola el cambio")
    func simple() throws {
        let e = try EntornoDespensa()
        try e.despensa.prepararUbicaciones()
        let u = try e.despensa.ubicaciones()[0]
        let p = try e.compra.crearProducto(nombre: "Sal")
        let a = try e.despensa.guardar(producto: p, en: u)
        let sinAgotados = try e.despensa.agotados().isEmpty
        #expect(a.level == .available && a.quantity == nil && sinAgotados)
        try e.despensa.cambiarNivel(a, a: .out)
        let agotados = try e.despensa.agotados().map(\.id)
        #expect(agotados == [a.id] && a.pendingSync)
    }

    @Test("Guardar dos veces el mismo producto en la misma ubicación no duplica")
    func sinDuplicados() throws {
        let e = try EntornoDespensa()
        try e.despensa.prepararUbicaciones()
        let u = try e.despensa.ubicaciones()[0]
        let p = try e.compra.crearProducto(nombre: "Arroz")
        let a = try e.despensa.guardar(producto: p, en: u)
        let b = try e.despensa.guardar(producto: p, en: u)
        let total = try e.despensa.existencias().count
        #expect(a.id == b.id && total == 1)
    }

    @Test("Caducidades: ordena de más urgente a menos y calcula los días, también los ya caducados")
    func caducidades() throws {
        let e = try EntornoDespensa()
        try e.despensa.prepararUbicaciones()
        let u = try e.despensa.ubicaciones()[0]
        let hoy = Date.now
        let cal = Calendar.current
        func prod(_ n: String, dias: Int?) throws -> PantryItem {
            let a = try e.despensa.guardar(producto: try e.compra.crearProducto(nombre: n), en: u)
            try e.despensa.fijarCaducidad(a, dias.flatMap { cal.date(byAdding: .day, value: $0, to: hoy) })
            return a
        }
        let ayer = try prod("Yogur", dias: -1), manana = try prod("Leche", dias: 1), lejos = try prod("Lata", dias: 90)
        _ = try prod("Sin fecha", dias: nil)
        let pronto = try e.despensa.caducanPronto(dias: 7, hoy: hoy)
        #expect(pronto.map(\.id) == [ayer.id, manana.id])
        #expect(PantryRepository.diasHastaCaducar(ayer, hoy: hoy) == -1)
        #expect(PantryRepository.diasHastaCaducar(manana, hoy: hoy) == 1)
        #expect(PantryRepository.diasHastaCaducar(lejos, hoy: hoy) == 90)
    }

    @Test("El catálogo propio encuentra un producto por su código de barras")
    func codigo() throws {
        let e = try EntornoDespensa()
        let p = try e.compra.crearProducto(nombre: "Leche", codigo: "8410000000017")
        let hallado = try e.despensa.producto(codigo: " 8410000000017 ")
        let ninguno = try e.despensa.producto(codigo: "000")
        let vacio = try e.despensa.producto(codigo: "")
        #expect(hallado?.id == p.id)
        #expect(ninguno == nil)
        #expect(vacio == nil)
    }

    @Test("El payload de una existencia hace ida y vuelta, con fechas de calendario")
    func payload() throws {
        let e = try EntornoDespensa()
        try e.despensa.prepararUbicaciones()
        let u = try e.despensa.ubicaciones()[0]
        let a = try e.despensa.guardar(producto: try e.compra.crearProducto(nombre: "Atún"), en: u, caduca: DiaCalendario.fecha("2027-03-05"))
        let copia = PantryItem.blank(id: a.id, ownerId: UUID(), createdAt: .now)
        copia.applyPayload(a.syncPayload())
        #expect(copia.productId == a.productId && copia.locationId == u.id && copia.expiresOn == "2027-03-05" && copia.level == .available)
    }
}
