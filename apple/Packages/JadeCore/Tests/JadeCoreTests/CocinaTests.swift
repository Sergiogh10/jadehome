import Foundation
import SwiftData
import Testing
@testable import JadeCore

@Suite("Escalado y disponibilidad")
struct EscaladoTests {
    @Test("Escala por comensales y da formato es_ES")
    func escala() {
        #expect(Escalado.cantidad(400, base: 2, comensales: 3) == 600)
        #expect(Escalado.cantidad(1, base: 4, comensales: 2) == 0.5)
        #expect(Escalado.texto(0.5) == "0,5")
        #expect(Escalado.texto(2) == "2")
        #expect(Escalado.texto(0.3333) == "0,33")
        #expect(Escalado.texto(1.0000001) == "1")
        #expect(Escalado.cantidad(10, base: 0, comensales: 4) == 10) // receta sin comensales: no divide por cero
    }

    @MainActor
    private func ing(producto: UUID?, unidad: String? = "g") -> RecipeIngredient {
        let i = RecipeIngredient(ownerId: UUID(), recipeId: UUID(), name: "Arroz", quantity: 300, unit: unidad)
        i.productId = producto
        return i
    }

    @MainActor
    private func existencia(_ p: UUID, cantidad: Double? = nil, nivel: Level? = nil, unidad: String? = "g") -> PantryItem {
        let e = PantryItem(ownerId: UUID(), productId: p, locationId: UUID())
        e.quantity = cantidad; e.unit = unidad
        e.levelRaw = nivel?.rawValue
        return e
    }

    @MainActor
    @Test("Exacta: suficiente, corta, agotada, unidad distinta y sin enlace")
    func exacta() {
        let p = UUID()
        let i = ing(producto: p)
        #expect(Disponibilidad.de(i, necesita: 300, despensa: [existencia(p, cantidad: 500)]) == .hay)
        #expect(Disponibilidad.de(i, necesita: 300, despensa: [existencia(p, cantidad: 100)]) == .poco)
        #expect(Disponibilidad.de(i, necesita: 300, despensa: [existencia(p, cantidad: 0)]) == .falta)
        #expect(Disponibilidad.de(i, necesita: 300, despensa: [existencia(p, cantidad: 100), existencia(p, cantidad: 250)]) == .hay) // suma varias ubicaciones
        #expect(Disponibilidad.de(i, necesita: 300, despensa: [existencia(p, cantidad: 2, unidad: "kg")]) == .hay) // no se puede comparar: no se inventa
        #expect(Disponibilidad.de(i, necesita: 300, despensa: []) == .falta)
        #expect(Disponibilidad.de(ing(producto: nil), necesita: 300, despensa: [existencia(p, cantidad: 500)]) == .sinEnlace)
    }

    @MainActor
    @Test("Simple: Hay, Poco y Agotado")
    func simple() {
        let p = UUID()
        let i = ing(producto: p)
        #expect(Disponibilidad.de(i, necesita: nil, despensa: [existencia(p, nivel: .available)]) == .hay)
        #expect(Disponibilidad.de(i, necesita: nil, despensa: [existencia(p, nivel: .low)]) == .poco)
        #expect(Disponibilidad.de(i, necesita: nil, despensa: [existencia(p, nivel: .out)]) == .falta)
        #expect(Disponibilidad.de(i, necesita: nil, despensa: [existencia(p, nivel: .out)]).cuentaComoFalta)
        #expect(!Disponibilidad.de(i, necesita: nil, despensa: [existencia(p, nivel: .available)]).cuentaComoFalta)
    }
}

@MainActor
private struct EntornoCocina {
    let container: ModelContainer
    let repo: RecipeRepository
    let yo = UUID.v7()
    init() throws {
        container = try JadeSchema.container(inMemory: true)
        repo = RecipeRepository(context: container.mainContext, currentUserId: yo)
    }
    func curry() throws -> Recipe {
        var d = DatosReceta(nombre: "Curry de pollo")
        d.comensales = 2; d.preparacion = 15; d.coccion = 25; d.categorias = ["Entre semana", " "]
        d.ingredientes = [DatosIngrediente(nombre: "Pollo", cantidad: 400, unidad: "g"), DatosIngrediente(nombre: "Cebolla", cantidad: 1, unidad: "ud"), DatosIngrediente(nombre: "  ")]
        d.pasos = [DatosPaso(texto: "Sofríe."), DatosPaso(texto: "Cuece.", temporizadorSegundos: 1200)]
        return try repo.guardar(d)
    }
}

@MainActor
@Suite("Recetario", .serialized)
struct RecetarioTests {
    @Test("Guarda receta, ingredientes y pasos en orden; ignora lo vacío y encola todo")
    func guardar() throws {
        let e = try EntornoCocina()
        let r = try e.curry()
        #expect(r.categories == ["Entre semana"] && r.totalMinutes == 40)
        #expect(try e.repo.ingredientes(de: r).map(\.name) == ["Pollo", "Cebolla"])
        #expect(try e.repo.pasos(de: r).map(\.timerSeconds) == [nil, 1200])
        // receta + 2 ingredientes + 2 pasos + 2 productos creados
        #expect(try e.repo.pendingCount() == 7)
    }

    @Test("Enlaza el ingrediente con un producto existente aunque cambie mayúsculas o tildes, y no duplica productos")
    func enlaza() throws {
        let e = try EntornoCocina()
        let compra = ShoppingRepository(context: e.container.mainContext, currentUserId: e.yo)
        let existente = try compra.crearProducto(nombre: "Cebolla")
        var d = DatosReceta(nombre: "Sofrito")
        d.ingredientes = [DatosIngrediente(nombre: "CEBOLLA", cantidad: 1, unidad: "ud"), DatosIngrediente(nombre: "Jamón", cantidad: 50, unidad: "g")]
        let r = try e.repo.guardar(d)
        let i = try e.repo.ingredientes(de: r)
        #expect(i[0].productId == existente.id)
        d.ingredientes = [DatosIngrediente(nombre: "jamon", cantidad: 80, unidad: "g")]
        let r2 = try e.repo.guardar(d)
        #expect(try e.repo.ingredientes(de: r2)[0].productId == i[1].productId)
        #expect(try e.container.mainContext.fetchCount(FetchDescriptor<Product>()) == 2)
    }

    @Test("Editar conserva los que siguen, actualiza, quita los que sobran y reordena")
    func editar() throws {
        let e = try EntornoCocina()
        let r = try e.curry()
        let ing = try e.repo.ingredientes(de: r)
        var d = DatosReceta(nombre: "Curry suave")
        d.comensales = 4
        d.ingredientes = [DatosIngrediente(id: ing[1].id, nombre: "Cebolla", cantidad: 2, unidad: "ud"), DatosIngrediente(nombre: "Arroz", cantidad: 300, unidad: "g")]
        d.pasos = [DatosPaso(texto: "Todo junto.")]
        _ = try e.repo.guardar(d, en: r)
        #expect(r.name == "Curry suave" && r.servings == 4)
        let tras = try e.repo.ingredientes(de: r)
        #expect(tras.map(\.name) == ["Cebolla", "Arroz"] && tras[0].id == ing[1].id && tras[0].quantity == 2)
        #expect(try e.repo.pasos(de: r).map(\.text) == ["Todo junto."])
    }

    @Test("Favorita, valoración acotada y borrar receta borra también sus ingredientes y pasos")
    func favoritaYBorrar() throws {
        let e = try EntornoCocina()
        let r = try e.curry()
        try e.repo.alternarFavorita(r)
        #expect(r.isFavorite)
        try e.repo.valorar(r, 9)
        #expect(r.rating == 5)
        try e.repo.valorar(r, nil)
        #expect(r.rating == nil)
        try e.repo.borrar(receta: r)
        #expect(try e.repo.recetas().isEmpty)
        #expect(try e.container.mainContext.fetchCount(FetchDescriptor<RecipeIngredient>()) == 0)
        #expect(try e.container.mainContext.fetchCount(FetchDescriptor<RecipeStep>()) == 0)
    }

    @Test("Busca por nombre, categoría o ingrediente, sin tildes ni mayúsculas, y filtra favoritas")
    func buscar() throws {
        let e = try EntornoCocina()
        let curry = try e.curry()
        var d = DatosReceta(nombre: "Tortilla de patatas")
        d.categorias = ["Cena"]
        d.ingredientes = [DatosIngrediente(nombre: "Huevos", cantidad: 6, unidad: "ud")]
        let tortilla = try e.repo.guardar(d)
        let todas = try e.repo.recetas()
        let porReceta = Dictionary(uniqueKeysWithValues: try todas.map { ($0.id, try e.repo.ingredientes(de: $0)) })
        #expect(BusquedaRecetas.filtrar(todas, texto: "TORTILLA", soloFavoritas: false).map(\.id) == [tortilla.id])
        #expect(BusquedaRecetas.filtrar(todas, texto: "entre semana", soloFavoritas: false).map(\.id) == [curry.id])
        #expect(BusquedaRecetas.filtrar(todas, texto: "huevos", soloFavoritas: false, ingredientes: porReceta).map(\.id) == [tortilla.id])
        #expect(BusquedaRecetas.filtrar(todas, texto: "", soloFavoritas: false).count == 2)
        try e.repo.alternarFavorita(curry)
        #expect(BusquedaRecetas.filtrar(todas, texto: "", soloFavoritas: true).map(\.id) == [curry.id])
    }

    @Test("«Añadir lo que falta»: solo lo que no hay o queda corto, escalado a los comensales, sin duplicar")
    func faltantes() throws {
        let e = try EntornoCocina()
        let r = try e.curry() // pollo 400 g y cebolla 1 ud para 2
        let ing = try e.repo.ingredientes(de: r)
        let pollo = ing[0].productId!, cebolla = ing[1].productId!
        let tengoPollo = PantryItem(ownerId: e.yo, productId: pollo, locationId: UUID())
        tengoPollo.quantity = 1000; tengoPollo.unit = "g"
        let cebollaSuelta = PantryItem(ownerId: e.yo, productId: cebolla, locationId: UUID())
        cebollaSuelta.quantity = 1; cebollaSuelta.unit = "ud"
        // Para 4 comensales hacen falta 800 g de pollo (hay 1000) y 2 cebollas (hay 1): falta 1.
        #expect(try e.repo.anadirFaltantesALaCompra(r, comensales: 4, despensa: [tengoPollo, cebollaSuelta]) == 1)
        let compra = ShoppingRepository(context: e.container.mainContext, currentUserId: e.yo)
        let lista = try #require(try compra.listas().first)
        let articulos = try compra.articulos(de: lista)
        #expect(articulos.map(\.name) == ["Cebolla"] && articulos[0].quantity == 1) // necesita 2 y hay 1: compra 1
        // Repetirlo suma a lo pendiente en vez de crear otro artículo.
        _ = try e.repo.anadirFaltantesALaCompra(r, comensales: 4, despensa: [tengoPollo, cebollaSuelta])
        #expect(try compra.articulos(de: lista).count == 1)
    }

    @Test("El payload de la receta y de sus partes hace ida y vuelta")
    func payload() throws {
        let e = try EntornoCocina()
        let r = try e.curry()
        r.rating = 4; r.isFavorite = true; r.source = "Helena"
        let copia = Recipe.blank(id: r.id, ownerId: e.yo, createdAt: .now)
        copia.applyPayload(r.syncPayload())
        #expect(copia.name == "Curry de pollo" && copia.rating == 4 && copia.isFavorite && copia.categories == ["Entre semana"] && copia.prepMinutes == 15 && copia.source == "Helena")
        let paso = try e.repo.pasos(de: r)[1]
        let pc = RecipeStep.blank(id: paso.id, ownerId: e.yo, createdAt: .now)
        pc.applyPayload(paso.syncPayload())
        #expect(pc.timerSeconds == 1200 && pc.recipeId == r.id)
        let slot = MealSlot(ownerId: e.yo, name: "Comida", position: 1)
        let sc = MealSlot.blank(id: slot.id, ownerId: e.yo, createdAt: .now)
        sc.applyPayload(slot.syncPayload())
        #expect(sc.name == "Comida" && sc.enabled)
        let entrada = MealPlanEntry(ownerId: e.yo, date: "2026-12-21", slotId: slot.id, servings: 3)
        entrada.recipeId = r.id; entrada.cookedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let ec = MealPlanEntry.blank(id: entrada.id, ownerId: e.yo, createdAt: .now)
        ec.applyPayload(entrada.syncPayload())
        #expect(ec.date == "2026-12-21" && ec.recipeId == r.id && ec.servings == 3 && ec.cookedAt == entrada.cookedAt)
    }
}

@MainActor
@Suite("Menú semanal", .serialized)
struct MenuSemanalTests {
    private func fecha(_ s: String) -> Date { DiaCalendario.fecha(s)! }

    @Test("La semana va de lunes a domingo, también si hoy es domingo")
    func semana() {
        #expect(DiaCalendario.texto(Semana.lunes(de: fecha("2026-12-16"))) == "2026-12-14") // miércoles
        #expect(DiaCalendario.texto(Semana.lunes(de: fecha("2026-12-14"))) == "2026-12-14") // lunes
        #expect(DiaCalendario.texto(Semana.lunes(de: fecha("2026-12-20"))) == "2026-12-14") // domingo
        let dias = Semana.dias(desde: fecha("2026-12-14"))
        #expect(dias.count == 7 && DiaCalendario.texto(dias[6]) == "2026-12-20")
    }

    @Test("Prepara Desayuno (apagado), Comida y Cena una sola vez")
    func momentos() throws {
        let c = try JadeSchema.container(inMemory: true)
        let repo = MealPlanRepository(context: c.mainContext, currentUserId: .v7())
        let m = try repo.prepararMomentos()
        #expect(m.map(\.name) == ["Desayuno", "Comida", "Cena"] && m.map(\.enabled) == [false, true, true])
        #expect(try repo.prepararMomentos().count == 3)
        #expect(try c.mainContext.fetchCount(FetchDescriptor<MealSlot>()) == 3)
        let extra = try repo.nuevoMomento("Merienda")
        #expect(extra.position == 3)
        try repo.activar(m[0], true)
        #expect(m[0].enabled)
    }

    @Test("Asignar pone la receta con sus comensales y sustituye lo que hubiera en ese hueco")
    func asignar() throws {
        let c = try JadeSchema.container(inMemory: true)
        let yo = UUID.v7()
        let repo = MealPlanRepository(context: c.mainContext, currentUserId: yo)
        let recetas = RecipeRepository(context: c.mainContext, currentUserId: yo)
        let comida = try repo.prepararMomentos()[1]
        var d = DatosReceta(nombre: "Curry"); d.comensales = 4
        let curry = try recetas.guardar(d)
        let lunes = fecha("2026-12-21")
        let e1 = try repo.asignar(dia: lunes, momento: comida, receta: curry)
        #expect(e1.servings == 4 && e1.recipeId == curry.id && e1.freeText == nil)
        let e2 = try repo.asignar(dia: lunes, momento: comida, textoLibre: "  Sobras ", comensales: 2)
        #expect(e2.id == e1.id && e2.recipeId == nil && e2.freeText == "Sobras" && e2.servings == 2)
        #expect(try repo.entradas(desde: lunes, hasta: lunes).count == 1)
        try repo.cambiarComensales(e2, 0)
        #expect(e2.servings == 1)
        #expect(try repo.entradas(desde: fecha("2026-12-22"), hasta: fecha("2026-12-27")).isEmpty)
        try repo.quitar(e2)
        #expect(try repo.entradas(desde: lunes, hasta: lunes).isEmpty)
    }

    @Test("Volver a poner una comida cocinada la deja sin cocinar")
    func reasignarCocinada() throws {
        let c = try JadeSchema.container(inMemory: true)
        let repo = MealPlanRepository(context: c.mainContext, currentUserId: .v7())
        let comida = try repo.prepararMomentos()[1]
        let e = try repo.asignar(dia: fecha("2026-12-21"), momento: comida, textoLibre: "Pizza")
        e.cookedAt = .now
        let otra = try repo.asignar(dia: fecha("2026-12-21"), momento: comida, textoLibre: "Pasta")
        #expect(otra.cookedAt == nil)
    }

    @Test("Propone descontar lo comparable, acotado a lo que hay, y deja que la persona corrija")
    func propuesta() throws {
        let c = try JadeSchema.container(inMemory: true)
        let yo = UUID.v7()
        let recetas = RecipeRepository(context: c.mainContext, currentUserId: yo)
        var d = DatosReceta(nombre: "Curry"); d.comensales = 2
        d.ingredientes = [
            DatosIngrediente(nombre: "Pollo", cantidad: 400, unidad: "g"), DatosIngrediente(nombre: "Arroz", cantidad: 150, unidad: "g"),
            DatosIngrediente(nombre: "Cebolla", cantidad: 1, unidad: "ud"), DatosIngrediente(nombre: "Sal", cantidad: 1, unidad: "pizca"),
        ]
        let r = try recetas.guardar(d)
        let ing = try recetas.ingredientes(de: r)
        let productos = try c.mainContext.fetch(FetchDescriptor<Product>())
        func existencia(_ i: Int, cantidad: Double? = nil, nivel: Level? = nil, unidad: String? = "g") -> PantryItem {
            let e = PantryItem(ownerId: yo, productId: ing[i].productId!, locationId: UUID())
            e.quantity = cantidad; e.unit = unidad; e.levelRaw = nivel?.rawValue
            return e
        }
        let pollo = existencia(0, cantidad: 300)          // hay 300 y la receta pide 400 → se propone 300
        let arroz = existencia(1, nivel: .available)      // simple → propone dejarlo en «poco»
        let cebolla = existencia(2, cantidad: 5, unidad: "kg") // otra unidad → no se propone nada
        var l = PropuestaCocinado.lineas(receta: r, ingredientes: ing, comensales: 2, despensa: [pollo, arroz, cebolla], productos: productos)
        #expect(l.count == 2)
        #expect(l[0].cantidad == 300 && l[0].enCasa == 300 && l[0].esExacto && l[0].nombre == "Pollo")
        #expect(l[1].nivel == .low && !l[1].esExacto)
        // Con 4 comensales y mucha despensa, escala.
        pollo.quantity = 2000
        l = PropuestaCocinado.lineas(receta: r, ingredientes: ing, comensales: 4, despensa: [pollo], productos: productos)
        #expect(l[0].cantidad == 800)
        // Dos ubicaciones del mismo producto: se descuenta de una sola.
        let otro = existencia(0, cantidad: 500)
        #expect(PropuestaCocinado.lineas(receta: r, ingredientes: ing, comensales: 2, despensa: [pollo, otro], productos: productos).count == 1)
        // Nada en casa: nada que proponer. Y «poco» propone «agotado».
        #expect(PropuestaCocinado.lineas(receta: r, ingredientes: ing, comensales: 2, despensa: [], productos: productos).isEmpty)
        let poco = existencia(1, nivel: .low)
        #expect(PropuestaCocinado.lineas(receta: r, ingredientes: ing, comensales: 2, despensa: [poco], productos: productos).first?.nivel == .out)
    }
}

@MainActor
@Suite("Modo cocina", .serialized)
struct ModoCocinaTests {
    private func ing(_ nombre: String) -> RecipeIngredient { RecipeIngredient(ownerId: UUID(), recipeId: UUID(), name: nombre, quantity: 1, unit: "ud") }

    @Test("Un paso muestra los ingredientes que nombra, sin importar tildes, mayúsculas ni plurales")
    func chips() {
        let todos = [ing("Contramuslos de pollo"), ing("Cebolla"), ing("Leche de coco"), ing("Arroz basmati"), ing("Cilantro fresco"), ing("Ajo")]
        func nombres(_ t: String) -> [String] { IngredientesDelPaso.de(t, ingredientes: todos).map(\.name) }
        #expect(nombres("Pica la CEBOLLA y sofríe 5 minutos") == ["Cebolla"])
        #expect(nombres("Añade el pollo en dados y dóralo.") == ["Contramuslos de pollo"])
        #expect(nombres("Vierte la leche de coco y cuece 20 minutos tapado.") == ["Leche de coco"])
        #expect(nombres("Sirve con el arroz y el cilantro por encima.") == ["Arroz basmati", "Cilantro fresco"])
        #expect(nombres("Corta las cebollas").contains("Cebolla")) // plural
        #expect(nombres("Precalienta el horno a 200 °C").isEmpty)
        #expect(nombres("Fresco y suave").isEmpty) // palabras de relleno no cuentan
        #expect(nombres("").isEmpty)
    }

    @Test("«Cocinar ahora» elige el momento que toca por la hora, el siguiente libre si está ocupado, y no pisa nada si no hay hueco")
    func cocinarAhora() throws {
        let c = try JadeSchema.container(inMemory: true)
        let yo = UUID.v7()
        let menu = MealPlanRepository(context: c.mainContext, currentUserId: yo)
        let recetas = RecipeRepository(context: c.mainContext, currentUserId: yo)
        let curry = try recetas.guardar(DatosReceta(nombre: "Curry"))
        let hoy = DiaCalendario.fecha("2026-12-16")!
        let mediodia = Calendar.jade.date(bySettingHour: 14, minute: 0, second: 0, of: hoy)!
        let e1 = try #require(try menu.cocinarAhora(receta: curry, comensales: 3, ahora: mediodia))
        let slots = try menu.momentos()
        #expect(slots.first { $0.id == e1.slotId }?.name == "Comida" && e1.servings == 3 && e1.recipeId == curry.id)
        // A la misma hora, la comida está ocupada: va a la cena (el desayuno está apagado).
        let e2 = try #require(try menu.cocinarAhora(receta: curry, comensales: 2, ahora: mediodia))
        #expect(slots.first { $0.id == e2.slotId }?.name == "Cena" && e2.id != e1.id)
        // Sin huecos: no se pisa lo planificado.
        #expect(try menu.cocinarAhora(receta: curry, comensales: 2, ahora: mediodia) == nil)
        #expect(try menu.entradas(desde: hoy, hasta: hoy).count == 2)
        // Por la mañana prefiere el desayuno si está activo.
        try menu.activar(slots[0], true)
        let manana = Calendar.jade.date(bySettingHour: 8, minute: 0, second: 0, of: DiaCalendario.fecha("2026-12-17")!)!
        let e3 = try #require(try menu.cocinarAhora(receta: curry, comensales: 2, ahora: manana))
        #expect(slots.first { $0.id == e3.slotId }?.name == "Desayuno")
    }
}
