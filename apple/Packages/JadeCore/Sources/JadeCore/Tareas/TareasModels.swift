import Foundation
import SwiftData

// Casa y tareas (docs/DATA_MODEL.md §7). `HomeTask` y no `Task`: así no choca con `Swift.Task` de concurrencia.

private func uuid(_ v: JSONValue?) -> UUID? { v?.stringValue.flatMap(UUID.init(uuidString:)) }
private func opcional(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
private func opcional(_ u: UUID?) -> JSONValue { u.map { .string($0.uuidString.lowercased()) } ?? .null }
private func texto(_ d: Date?) -> JSONValue { d.map { .string(ISO8601DateFormatter.conFracciones.string(from: $0)) } ?? .null }
private func fecha(_ v: JSONValue?) -> Date? {
    guard let s = v?.stringValue else { return nil }
    return ISO8601DateFormatter.conFracciones.date(from: s) ?? ISO8601DateFormatter().date(from: s)
}

public enum Assignment: String, Codable, Sendable, CaseIterable { case unassigned, assigned, shared, rotating }
public enum Priority: String, Codable, Sendable, CaseIterable { case none, low, medium, high }
public enum RoomType: String, Codable, Sendable, CaseIterable { case living, kitchen, bedroom, bathroom, terrace, office, garage, storage, general, custom }

@Model
public final class Room {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var name: String
    public var typeRaw: String

    public init(id: UUID = .v7(), ownerId: UUID, name: String, type: RoomType = .general, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.name = name; self.typeRaw = type.rawValue
    }
}

extension Room: SyncableRecord {
    public static var entityName: String { "rooms" }
    public static func predicate(id: UUID) -> Predicate<Room> { #Predicate<Room> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Room { Room(id: id, ownerId: ownerId, name: "", now: createdAt) }
    public func syncPayload() -> JSONObject { ["name": .string(name), "type": .string(typeRaw)] }
    public func applyPayload(_ d: JSONObject) {
        name = d["name"]?.stringValue ?? name
        typeRaw = d["type"]?.stringValue ?? typeRaw
    }
}

@Model
public final class TaskList {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var scopeRaw: String
    public var name: String
    public var icon: String

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind, name: String, icon: String = "checklist", now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.name = name; self.icon = icon
    }
    public var scope: ScopeKind { get { ScopeKind(rawValue: scopeRaw) ?? .personal } set { scopeRaw = newValue.rawValue } }
}

extension TaskList: SyncableRecord {
    public static var entityName: String { "task_lists" }
    public static func predicate(id: UUID) -> Predicate<TaskList> { #Predicate<TaskList> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> TaskList { TaskList(id: id, ownerId: ownerId, scope: .personal, name: "", now: createdAt) }
    public func syncPayload() -> JSONObject { ["name": .string(name), "icon": .string(icon), "scope": .string(scopeRaw)] }
    public func applyPayload(_ d: JSONObject) {
        name = d["name"]?.stringValue ?? name
        icon = d["icon"]?.stringValue ?? icon
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
    }
}

@Model
public final class HomeTask {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var scopeRaw: String
    public var listId: UUID?
    public var parentId: UUID?
    public var title: String
    public var notes: String?
    public var assignmentRaw: String
    public var assigneeId: UUID?
    /// Orden de turnos (ids de integrantes), para el turno alterno.
    public var rotation: [String]?
    public var priorityRaw: String
    /// Día sin hora (`YYYY-MM-DD`) y hora opcional (`HH:mm`).
    public var dueDate: String?
    public var dueTime: String?
    public var rrule: String?
    public var roomId: UUID?
    public var completedAt: Date?
    public var completedBy: UUID?

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind, title: String, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.listId = nil; self.parentId = nil; self.title = title; self.notes = nil
        self.assignmentRaw = Assignment.unassigned.rawValue; self.assigneeId = nil; self.rotation = nil
        self.priorityRaw = Priority.none.rawValue; self.dueDate = nil; self.dueTime = nil; self.rrule = nil
        self.roomId = nil; self.completedAt = nil; self.completedBy = nil
    }

    public var scope: ScopeKind { get { ScopeKind(rawValue: scopeRaw) ?? .personal } set { scopeRaw = newValue.rawValue } }
    public var assignment: Assignment { get { Assignment(rawValue: assignmentRaw) ?? .unassigned } set { assignmentRaw = newValue.rawValue } }
    public var priority: Priority { get { Priority(rawValue: priorityRaw) ?? .none } set { priorityRaw = newValue.rawValue } }
    public var isDone: Bool { completedAt != nil }
    public var isRecurring: Bool { !(rrule ?? "").isEmpty }
    public var dueDay: Date? { DiaCalendario.fecha(dueDate) }
}

extension HomeTask: SyncableRecord {
    public static var entityName: String { "tasks" }
    public static func predicate(id: UUID) -> Predicate<HomeTask> { #Predicate<HomeTask> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> HomeTask { HomeTask(id: id, ownerId: ownerId, scope: .personal, title: "", now: createdAt) }
    public func syncPayload() -> JSONObject {
        [
            "scope": .string(scopeRaw), "listId": opcional(listId), "parentId": opcional(parentId), "title": .string(title), "notes": opcional(notes),
            "assignment": .string(assignmentRaw), "assigneeId": opcional(assigneeId),
            "rotation": rotation.map { .array($0.map { .string($0) }) } ?? .null,
            "priority": .string(priorityRaw), "dueDate": opcional(dueDate), "dueTime": opcional(dueTime), "rrule": opcional(rrule),
            "roomId": opcional(roomId), "completedAt": texto(completedAt), "completedBy": opcional(completedBy),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        listId = uuid(d["listId"])
        parentId = uuid(d["parentId"])
        title = d["title"]?.stringValue ?? title
        notes = d["notes"]?.stringValue
        assignmentRaw = d["assignment"]?.stringValue ?? assignmentRaw
        assigneeId = uuid(d["assigneeId"])
        if case .array(let a)? = d["rotation"] { rotation = a.compactMap(\.stringValue) } else { rotation = nil }
        priorityRaw = d["priority"]?.stringValue ?? priorityRaw
        dueDate = d["dueDate"]?.stringValue
        dueTime = d["dueTime"]?.stringValue
        rrule = d["rrule"]?.stringValue
        roomId = uuid(d["roomId"])
        completedAt = fecha(d["completedAt"])
        completedBy = uuid(d["completedBy"])
    }
}

/// Historial de tareas hechas. Solo se añade; hereda el ámbito de su tarea.
@Model
public final class TaskCompletion {
    @Attribute(.unique) public var id: UUID
    public var ownerId: UUID
    public var version: Int
    public var serverSeq: Int64
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var pendingSync: Bool
    public var conflictData: Data?
    public var scopeRaw: String
    public var taskId: UUID
    public var taskTitle: String
    public var completedBy: UUID
    public var completedAt: Date

    public init(id: UUID = .v7(), ownerId: UUID, scope: ScopeKind, taskId: UUID, taskTitle: String, completedBy: UUID, completedAt: Date, now: Date = .now) {
        self.id = id; self.ownerId = ownerId; self.version = 0; self.serverSeq = 0
        self.createdAt = now; self.updatedAt = now; self.deletedAt = nil; self.pendingSync = true; self.conflictData = nil
        self.scopeRaw = scope.rawValue; self.taskId = taskId; self.taskTitle = taskTitle; self.completedBy = completedBy; self.completedAt = completedAt
    }
    public var scope: ScopeKind { get { ScopeKind(rawValue: scopeRaw) ?? .personal } set { scopeRaw = newValue.rawValue } }
}

extension TaskCompletion: SyncableRecord {
    public static var entityName: String { "task_completions" }
    public static func predicate(id: UUID) -> Predicate<TaskCompletion> { #Predicate<TaskCompletion> { $0.id == id } }
    public static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> TaskCompletion {
        TaskCompletion(id: id, ownerId: ownerId, scope: .personal, taskId: UUID(), taskTitle: "", completedBy: ownerId, completedAt: createdAt, now: createdAt)
    }
    public func syncPayload() -> JSONObject {
        [
            "scope": .string(scopeRaw), "taskId": opcional(taskId), "taskTitle": .string(taskTitle), "completedBy": opcional(completedBy),
            "completedAt": texto(completedAt),
        ]
    }
    public func applyPayload(_ d: JSONObject) {
        scopeRaw = d["scope"]?.stringValue ?? scopeRaw
        taskId = uuid(d["taskId"]) ?? taskId
        taskTitle = d["taskTitle"]?.stringValue ?? taskTitle
        completedBy = uuid(d["completedBy"]) ?? completedBy
        completedAt = fecha(d["completedAt"]) ?? completedAt
    }
}
