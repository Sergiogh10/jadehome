import Foundation
import SwiftData

public struct DatosTarea: Sendable {
    public var titulo: String
    public var ambito: ScopeKind
    public var notas: String? = nil
    public var asignacion: Assignment = .unassigned
    public var responsable: UUID? = nil
    /// Dos integrantes, en orden de turno (solo para `.rotating`).
    public var turnos: [UUID] = []
    public var prioridad: Priority = .none
    public var vence: Date? = nil
    public var hora: String? = nil
    public var recurrencia: Recurrencia? = nil
    public var estancia: UUID? = nil
    public var lista: UUID? = nil
    public init(titulo: String, ambito: ScopeKind) { self.titulo = titulo; self.ambito = ambito }
}

/// Tareas del hogar: asignación, turnos alternos, recurrencias y subtareas. Las vistas solo llaman a esto.
@MainActor
public final class TasksRepository: SyncWriter {

    @discardableResult
    public func crear(_ d: DatosTarea, padre: HomeTask? = nil) throws -> HomeTask {
        // Una subtarea hereda el ámbito de su tarea: no puede quedar a la vista de quien no ve la principal.
        let t = HomeTask(ownerId: currentUserId, scope: padre?.scope ?? d.ambito, title: d.titulo.trimmingCharacters(in: .whitespaces), now: now())
        t.parentId = padre?.id
        aplicar(d, a: t)
        try insertar(t)
        try context.save()
        return t
    }

    public func editar(_ t: HomeTask, con d: DatosTarea) throws {
        t.title = d.titulo.trimmingCharacters(in: .whitespaces)
        // Solo quien creó la tarea cambia su ámbito (el servidor también lo exige).
        if t.ownerId == currentUserId, t.parentId == nil { t.scope = d.ambito }
        aplicar(d, a: t)
        try tocar(t)
        try context.save()
    }

    private func aplicar(_ d: DatosTarea, a t: HomeTask) {
        t.notes = d.notas?.isEmpty == false ? d.notas : nil
        t.priority = d.prioridad
        t.dueDate = d.vence.map(DiaCalendario.texto)
        t.dueTime = d.vence == nil ? nil : d.hora
        t.rrule = d.vence == nil ? nil : d.recurrencia?.rrule // sin fecha no hay recurrencia que calcular
        t.roomId = d.estancia
        t.listId = d.lista
        // Una tarea personal no se asigna a nadie.
        if t.scope == .personal {
            t.assignment = .unassigned; t.assigneeId = nil; t.rotation = nil
        } else {
            t.assignment = d.asignacion
            t.assigneeId = d.asignacion == .assigned ? d.responsable : (d.asignacion == .rotating ? d.turnos.first : nil)
            t.rotation = d.asignacion == .rotating ? d.turnos.map { $0.uuidString.lowercased() } : nil
        }
    }

    /// Completa una tarea. Si se repite, queda abierta con la siguiente fecha (y el siguiente turno si es alterno);
    /// si no, queda hecha. Siempre deja una entrada en el historial.
    public func completar(_ t: HomeTask) throws {
        let ahora = now()
        try insertar(TaskCompletion(ownerId: currentUserId, scope: t.scope, taskId: t.id, taskTitle: t.title, completedBy: currentUserId, completedAt: ahora, now: ahora))
        if t.isRecurring, let r = Recurrencia(t.rrule), let vence = t.dueDay {
            t.dueDate = DiaCalendario.texto(r.siguiente(tras: vence, hoy: ahora))
            if t.assignment == .rotating, let orden = t.rotation, let siguiente = Turnos.siguiente(en: orden, tras: currentUserId) {
                t.assigneeId = UUID(uuidString: siguiente)
            }
            // Las subtareas vuelven a quedar por hacer para la siguiente vuelta.
            for s in try subtareas(de: t) where s.isDone { s.completedAt = nil; s.completedBy = nil; try tocar(s) }
        } else {
            t.completedAt = ahora
            t.completedBy = currentUserId
        }
        try tocar(t)
        try context.save()
    }

    public func reabrir(_ t: HomeTask) throws {
        t.completedAt = nil
        t.completedBy = nil
        try tocar(t)
        try context.save()
    }

    public func borrar(tarea t: HomeTask) throws {
        for s in try subtareas(de: t) { try borrar(s) }
        try borrar(t)
        try context.save()
    }

    public func subtareas(de t: HomeTask) throws -> [HomeTask] {
        let id = t.id
        return try context.fetch(FetchDescriptor<HomeTask>(predicate: #Predicate { $0.parentId == id && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt)]))
    }

    @discardableResult
    public func crearEstancia(nombre: String, tipo: RoomType = .general) throws -> Room {
        let r = Room(ownerId: currentUserId, name: nombre.trimmingCharacters(in: .whitespaces), type: tipo, now: now())
        try insertar(r)
        try context.save()
        return r
    }
}

/// Las cuatro vistas de tareas (docs/ROADMAP.md, fase 2). Son funciones puras sobre las tareas ya cargadas.
public enum VistasTareas {
    /// Lo de hoy y lo atrasado, sin subtareas ni lo ya hecho.
    public static func hoy(_ tareas: [HomeTask], hoy: Date = .now, calendario: Calendar = .jade) -> [HomeTask] {
        let limite = calendario.startOfDay(for: hoy)
        return abiertas(tareas).filter { ($0.dueDay.map { $0 <= limite }) ?? false }.sorted(by: porVencimiento)
    }

    /// Lo que vence de lunes a domingo de la semana de `hoy` (incluye lo atrasado de esa semana).
    public static func semana(_ tareas: [HomeTask], hoy: Date = .now, calendario: Calendar = .jade) -> [HomeTask] {
        guard let semana = calendario.dateInterval(of: .weekOfYear, for: hoy) else { return [] }
        return abiertas(tareas).filter { t in t.dueDay.map { $0 < semana.end } ?? false }.sorted(by: porVencimiento)
    }

    /// Por responsable. Lo compartido cuenta para quien aparezca en la lista de turnos o para todos; sin responsable va a `nil`.
    public static func porPersona(_ tareas: [HomeTask], integrantes: [UUID]) -> [UUID?: [HomeTask]] {
        var grupos: [UUID?: [HomeTask]] = [:]
        for t in abiertas(tareas) {
            switch t.assignment {
            case .assigned, .rotating: grupos[t.assigneeId, default: []].append(t)
            case .shared: for i in integrantes { grupos[i, default: []].append(t) }
            case .unassigned: grupos[nil, default: []].append(t)
            }
        }
        return grupos.mapValues { $0.sorted(by: porVencimiento) }
    }

    public static func porEstancia(_ tareas: [HomeTask]) -> [UUID?: [HomeTask]] {
        Dictionary(grouping: abiertas(tareas), by: \.roomId).mapValues { $0.sorted(by: porVencimiento) }
    }

    private static func abiertas(_ t: [HomeTask]) -> [HomeTask] { t.filter { $0.deletedAt == nil && $0.parentId == nil && !$0.isDone } }

    private static func porVencimiento(_ a: HomeTask, _ b: HomeTask) -> Bool {
        let (x, y) = (a.dueDay ?? .distantFuture, b.dueDay ?? .distantFuture)
        return x == y ? a.priority.orden > b.priority.orden : x < y
    }
}

extension Priority {
    var orden: Int { switch self { case .none: 0; case .low: 1; case .medium: 2; case .high: 3 } }
}
