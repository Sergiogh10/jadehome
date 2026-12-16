import Foundation
import SwiftData
import Testing
@testable import JadeCore

private let cal = Calendar.jade
private func dia(_ s: String) -> Date { DiaCalendario.fecha(s)! }

@Suite("Recurrencias y turnos")
struct RecurrenciaTests {
    @Test("Lee y vuelve a escribir un RRULE")
    func ida() throws {
        let r = try #require(Recurrencia("FREQ=WEEKLY;INTERVAL=2;BYDAY=TH,MO"))
        #expect(r.frecuencia == .weekly && r.intervalo == 2 && r.dias == [1, 4])
        #expect(r.rrule == "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH")
        #expect(Recurrencia("FREQ=SOMETIMES") == nil)
        #expect(Recurrencia("FREQ=DAILY;INTERVAL=0") == nil)
        #expect(Recurrencia("") == nil)
    }

    @Test("Diaria y mensual avanzan desde el vencimiento, nunca a una fecha pasada")
    func simples() {
        let d = Recurrencia(frecuencia: .daily)
        #expect(d.siguiente(tras: dia("2026-12-16"), hoy: dia("2026-12-16")) == dia("2026-12-17"))
        // Hecha con retraso: la siguiente es mañana, no ayer.
        #expect(d.siguiente(tras: dia("2026-12-10"), hoy: dia("2026-12-16")) == dia("2026-12-17"))
        // Hecha por adelantado: no se salta la siguiente.
        #expect(d.siguiente(tras: dia("2026-12-20"), hoy: dia("2026-12-16")) == dia("2026-12-21"))
        let m = Recurrencia(frecuencia: .monthly)
        #expect(m.siguiente(tras: dia("2026-01-31"), hoy: dia("2026-01-31")) == dia("2026-02-28"))
        #expect(Recurrencia(frecuencia: .yearly).siguiente(tras: dia("2026-12-16"), hoy: dia("2026-12-16")) == dia("2027-12-16"))
    }

    @Test("Semanal con días: salta al siguiente día marcado y, al acabar la semana, al primero de la siguiente")
    func semanal() {
        let r = Recurrencia(frecuencia: .weekly, dias: [1, 4]) // lunes y jueves
        // 2026-12-14 es lunes
        #expect(r.siguiente(tras: dia("2026-12-14"), hoy: dia("2026-12-14")) == dia("2026-12-17"))
        #expect(r.siguiente(tras: dia("2026-12-17"), hoy: dia("2026-12-17")) == dia("2026-12-21"))
        // Hecha el sábado una tarea que vencía el jueves: la siguiente es el lunes.
        #expect(r.siguiente(tras: dia("2026-12-17"), hoy: dia("2026-12-19")) == dia("2026-12-21"))
        // Cada dos semanas.
        let q = Recurrencia(frecuencia: .weekly, intervalo: 2, dias: [1])
        #expect(q.siguiente(tras: dia("2026-12-14"), hoy: dia("2026-12-14")) == dia("2026-12-28"))
    }

    @Test("Con fechas absurdas termina y devuelve una fecha futura en vez de colgarse")
    func fechasAbsurdas() {
        let hoy = dia("2026-12-16")
        let lejana = Date(timeIntervalSince1970: 253_402_214_400) // año 9999
        for f in [Recurrencia.Frecuencia.daily, .weekly, .monthly, .yearly] {
            #expect(Recurrencia(frecuencia: f).siguiente(tras: lejana, hoy: hoy) > hoy)
        }
        // Muy atrasada, pero dentro de lo razonable: sigue calculando bien.
        #expect(Recurrencia(frecuencia: .daily).siguiente(tras: dia("2020-01-01"), hoy: hoy) == dia("2026-12-17"))
    }

    @Test("Turno alterno: el siguiente es el que va detrás; si no estaba, el primero")
    func turnos() {
        let a = UUID(), b = UUID(), c = UUID()
        let orden = [a, b].map { $0.uuidString.lowercased() }
        #expect(Turnos.siguiente(en: orden, tras: a) == orden[1])
        #expect(Turnos.siguiente(en: orden, tras: b) == orden[0])
        #expect(Turnos.siguiente(en: orden, tras: c) == orden[0])
        #expect(Turnos.siguiente(en: [], tras: a) == nil)
    }
}

@MainActor
private struct EntornoTareas {
    let container: ModelContainer
    let repo: TasksRepository
    let yo = UUID.v7()
    let otra = UUID.v7()
    init() throws {
        container = try JadeSchema.container(inMemory: true)
        repo = TasksRepository(context: container.mainContext, currentUserId: yo)
    }
}

@MainActor
@Suite("Tareas", .serialized)
struct TareasTests {
    @Test("Una tarea personal nunca se asigna; una subtarea hereda el ámbito de su tarea")
    func ambito() throws {
        let e = try EntornoTareas()
        var d = DatosTarea(titulo: "Cita médica", ambito: .personal)
        d.asignacion = .assigned; d.responsable = e.otra
        let t = try e.repo.crear(d)
        #expect(t.assignment == .unassigned && t.assigneeId == nil)
        var s = DatosTarea(titulo: "Llamar", ambito: .family)
        s.asignacion = .assigned; s.responsable = e.otra
        let sub = try e.repo.crear(s, padre: t)
        #expect(sub.scope == .personal && sub.parentId == t.id)
    }

    @Test("Completar una tarea de una vez la deja hecha y anota el historial; reabrir la devuelve")
    func completar() throws {
        let e = try EntornoTareas()
        let t = try e.repo.crear(DatosTarea(titulo: "Sacar la basura", ambito: .family))
        try e.repo.completar(t)
        #expect(t.isDone && t.completedBy == e.yo)
        let historial = try e.container.mainContext.fetch(FetchDescriptor<TaskCompletion>())
        #expect(historial.count == 1 && historial[0].scope == .family && historial[0].taskTitle == "Sacar la basura")
        try e.repo.reabrir(t)
        #expect(!t.isDone)
    }

    @Test("Completar una recurrente la deja abierta con la siguiente fecha y reinicia las subtareas")
    func recurrente() throws {
        let e = try EntornoTareas()
        var d = DatosTarea(titulo: "Limpiar el baño", ambito: .family)
        d.vence = Calendar.current.startOfDay(for: .now)
        d.recurrencia = Recurrencia(frecuencia: .weekly)
        let t = try e.repo.crear(d)
        let sub = try e.repo.crear(DatosTarea(titulo: "Espejo", ambito: .family), padre: t)
        try e.repo.completar(sub)
        try e.repo.completar(t)
        #expect(!t.isDone)
        #expect(t.dueDay == Calendar.current.date(byAdding: .day, value: 7, to: Calendar.current.startOfDay(for: .now)))
        #expect(!sub.isDone)
    }

    @Test("Turno alterno: al completar, pasa a la otra persona")
    func alterno() throws {
        let e = try EntornoTareas()
        var d = DatosTarea(titulo: "Cocinar", ambito: .family)
        d.asignacion = .rotating; d.turnos = [e.yo, e.otra]
        d.vence = Calendar.current.startOfDay(for: .now); d.recurrencia = Recurrencia(frecuencia: .daily)
        let t = try e.repo.crear(d)
        #expect(t.assigneeId == e.yo)
        try e.repo.completar(t)
        #expect(t.assigneeId == e.otra)
    }

    @Test("Sin fecha no se guarda recurrencia")
    func sinFecha() throws {
        let e = try EntornoTareas()
        var d = DatosTarea(titulo: "Algún día", ambito: .family)
        d.recurrencia = Recurrencia(frecuencia: .daily)
        #expect(try e.repo.crear(d).rrule == nil)
    }

    @Test("Vistas: Hoy incluye lo atrasado, Semana llega al domingo, Por persona reparte lo compartido, Por estancia agrupa")
    func vistas() throws {
        let e = try EntornoTareas()
        let hoy = dia("2026-12-16") // miércoles
        let cocina = try e.repo.crearEstancia(nombre: "Cocina", tipo: .kitchen)
        func nueva(_ t: String, _ vence: String?, _ f: (inout DatosTarea) -> Void = { _ in }) throws -> HomeTask {
            var d = DatosTarea(titulo: t, ambito: .family)
            d.vence = vence.map(dia)
            f(&d)
            return try e.repo.crear(d)
        }
        let atrasada = try nueva("Atrasada", "2026-12-14")
        let deHoy = try nueva("De hoy", "2026-12-16") { $0.estancia = cocina.id }
        let viernes = try nueva("Viernes", "2026-12-18") { $0.asignacion = .assigned; $0.responsable = e.otra }
        let lunes = try nueva("Lunes que viene", "2026-12-21") { $0.asignacion = .shared }
        let sinFecha = try nueva("Sin fecha", nil)
        let hecha = try nueva("Hecha", "2026-12-16")
        try e.repo.completar(hecha)
        let todas = [atrasada, deHoy, viernes, lunes, sinFecha, hecha]

        #expect(VistasTareas.hoy(todas, hoy: hoy).map(\.title) == ["Atrasada", "De hoy"])
        #expect(VistasTareas.semana(todas, hoy: hoy).map(\.title) == ["Atrasada", "De hoy", "Viernes"])
        let personas = VistasTareas.porPersona(todas, integrantes: [e.yo, e.otra])
        #expect(Set(personas[e.otra]?.map(\.title) ?? []) == ["Viernes", "Lunes que viene"])
        #expect(Set(personas[e.yo]?.map(\.title) ?? []) == ["Lunes que viene"])
        #expect(Set(personas[nil]?.map(\.title) ?? []) == ["Atrasada", "De hoy", "Sin fecha"])
        let estancias = VistasTareas.porEstancia(todas)
        #expect(estancias[cocina.id]?.map(\.title) == ["De hoy"])
    }

    @Test("El payload de una tarea hace ida y vuelta, también el turno alterno")
    func payload() throws {
        let e = try EntornoTareas()
        var d = DatosTarea(titulo: "Colada", ambito: .family)
        d.asignacion = .rotating; d.turnos = [e.yo, e.otra]; d.vence = dia("2026-12-20"); d.hora = "18:30"
        d.recurrencia = Recurrencia(frecuencia: .weekly, dias: [7]); d.prioridad = .high
        let t = try e.repo.crear(d)
        let copia = HomeTask.blank(id: t.id, ownerId: e.otra, createdAt: .now)
        copia.applyPayload(t.syncPayload())
        #expect(copia.title == "Colada" && copia.assignment == .rotating && copia.rotation == t.rotation && copia.dueDate == "2026-12-20")
        #expect(copia.dueTime == "18:30" && copia.rrule == "FREQ=WEEKLY;BYDAY=SU" && copia.priority == .high && copia.scope == .family)
    }
}
