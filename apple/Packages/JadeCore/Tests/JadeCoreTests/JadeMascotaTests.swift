import Foundation
import SwiftData
import Testing
@testable import JadeCore

@MainActor
private struct EntornoJade {
    let container: ModelContainer
    let repo: PetRepository
    let yo = UUID.v7()
    init() throws {
        container = try JadeSchema.container(inMemory: true)
        repo = PetRepository(context: container.mainContext, currentUserId: yo)
    }
}

@MainActor
@Suite("Jade", .serialized)
struct JadeMascotaTests {
    @Test("Crea la ficha y calcula la edad")
    func ficha() throws {
        let e = try EntornoJade()
        let nac = Calendar.jade.date(byAdding: .year, value: -4, to: .now)!
        let jade = try e.repo.crearMascota(nombre: "  Jade ", nacimiento: nac)
        #expect(jade.name == "Jade" && jade.species == .cat && jade.edad() == 4)
        #expect(try e.repo.mascotas().count == 1)
        #expect(try e.repo.crearMascota(nombre: "Sin fecha").edad() == nil)
    }

    @Test("«Ha comido» queda registrado con quién y cuándo, y se puede deshacer")
    func comida() throws {
        let e = try EntornoJade()
        let jade = try e.repo.crearMascota(nombre: "Jade")
        let ev = try e.repo.registrar(.fed, de: jade)
        #expect(ev.performedBy == e.yo && ev.pendingSync)
        #expect(ResumenMascota.comidasDeHoy(try e.repo.eventos(de: jade)).count == 1)
        try e.repo.deshacer(ev)
        #expect(try e.repo.eventos(de: jade).isEmpty)
    }

    @Test("Las comidas de hoy no incluyen las de ayer y salen en orden")
    func comidasHoy() throws {
        let e = try EntornoJade()
        let jade = try e.repo.crearMascota(nombre: "Jade")
        let hoy = Date.now
        let ayer = Calendar.jade.date(byAdding: .day, value: -1, to: hoy)!
        try e.repo.registrar(.fed, de: jade, cuando: ayer)
        let tarde = try e.repo.registrar(.fed, de: jade, cuando: hoy)
        let pronto = try e.repo.registrar(.fed, de: jade, cuando: hoy.addingTimeInterval(-60))
        #expect(ResumenMascota.comidasDeHoy(try e.repo.eventos(de: jade), hoy: hoy).map(\.id) == [pronto.id, tarde.id])
    }

    @Test("Los cuidados se distinguen por detalle: la última de «Arenero limpio» no es la de «Cepillado»")
    func cuidados() throws {
        let e = try EntornoJade()
        let jade = try e.repo.crearMascota(nombre: "Jade")
        try e.repo.registrar(.care, de: jade, detalle: "Arenero limpio", cuando: .now.addingTimeInterval(-3600))
        let cepillo = try e.repo.registrar(.care, de: jade, detalle: "Cepillado", cuando: .now.addingTimeInterval(-100))
        let todos = try e.repo.eventos(de: jade)
        #expect(ResumenMascota.ultima(todos, .care, detalle: "Cepillado")?.id == cepillo.id)
        #expect(ResumenMascota.ultima(todos, .care, detalle: "Arenero limpio")?.id != cepillo.id)
        #expect(ResumenMascota.ultima(todos, .medication) == nil)
    }

    @Test("Peso: solo se guarda en eventos de peso y la tendencia ignora variaciones de 100 g")
    func peso() throws {
        let e = try EntornoJade()
        let jade = try e.repo.crearMascota(nombre: "Jade")
        #expect(try e.repo.registrar(.fed, de: jade, kg: 9).value == nil)
        let base = Date.now
        try e.repo.registrar(.weight, de: jade, kg: 4.0, cuando: base.addingTimeInterval(-86400 * 60))
        try e.repo.registrar(.weight, de: jade, kg: 4.15, cuando: base.addingTimeInterval(-86400 * 30))
        let pesos = ResumenMascota.pesos(try e.repo.eventos(de: jade))
        #expect(pesos.map(\.kg) == [4.0, 4.15])
        #expect(ResumenMascota.tendencia(pesos) == .sube)
        try e.repo.registrar(.weight, de: jade, kg: 4.2, cuando: base)
        #expect(ResumenMascota.tendencia(ResumenMascota.pesos(try e.repo.eventos(de: jade))) == .estable)
        #expect(ResumenMascota.tendencia([]) == nil)
    }

    @Test("Próximos avisos: cuenta solo el último de cada tipo y ordena por fecha")
    func proximos() throws {
        let e = try EntornoJade()
        let jade = try e.repo.crearMascota(nombre: "Jade")
        let d = { (n: Int) in Calendar.jade.date(byAdding: .day, value: n, to: .now)! }
        try e.repo.registrar(.vaccine, de: jade, proxima: d(30), cuando: .now.addingTimeInterval(-86400 * 300)) // sustituida
        try e.repo.registrar(.vaccine, de: jade, proxima: d(365), cuando: .now.addingTimeInterval(-86400))
        try e.repo.registrar(.deworming, de: jade, proxima: d(5), cuando: .now.addingTimeInterval(-86400 * 20))
        try e.repo.registrar(.fed, de: jade)
        let p = ResumenMascota.proximos(try e.repo.eventos(de: jade))
        #expect(p.map(\.type) == [.deworming, .vaccine])
    }

    @Test("Rutinas: solo las activas y el payload hace ida y vuelta")
    func rutinas() throws {
        let e = try EntornoJade()
        let jade = try e.repo.crearMascota(nombre: "Jade")
        let r = try e.repo.crearRutina(para: jade, tipo: .fed, nombre: "Pienso noche", hora: "21:00", dosis: "50 g")
        let apagada = try e.repo.crearRutina(para: jade, tipo: .medication, nombre: "Vieja", hora: nil)
        apagada.active = false
        #expect(try e.repo.rutinas(de: jade).map(\.name) == ["Pienso noche"])
        let copia = PetSchedule.blank(id: r.id, ownerId: e.yo, createdAt: .now)
        copia.applyPayload(r.syncPayload())
        #expect(copia.name == "Pienso noche" && copia.timeOfDay == "21:00" && copia.dose == "50 g" && copia.active)
        let ev = try e.repo.registrar(.weight, de: jade, kg: 4.25)
        let ec = PetEvent.blank(id: ev.id, ownerId: e.yo, createdAt: .now)
        ec.applyPayload(ev.syncPayload())
        #expect(ec.value == 4.25 && ec.type == .weight && ec.petId == jade.id)
    }
}
