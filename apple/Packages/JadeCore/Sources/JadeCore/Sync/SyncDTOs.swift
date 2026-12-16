import Foundation

public enum ScopeKind: String, Codable, Sendable, CaseIterable { case personal, family }

public struct SyncRecordDTO: Codable, Equatable, Sendable {
    public var entity: String
    public var id: UUID
    public var version: Int
    public var serverSeq: Int64
    public var ownerId: UUID
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var data: JSONObject
    public init(entity: String = Tag.entityName, id: UUID, version: Int, serverSeq: Int64, ownerId: UUID, createdAt: Date, updatedAt: Date, deletedAt: Date? = nil, data: JSONObject) {
        self.entity = entity; self.id = id; self.version = version; self.serverSeq = serverSeq; self.ownerId = ownerId
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.deletedAt = deletedAt; self.data = data
    }

    private enum CodingKeys: String, CodingKey { case entity, id, version, serverSeq, ownerId, createdAt, updatedAt, deletedAt, data }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Los conflictos guardados antes de la fase 2 no traen `entity`: eran siempre etiquetas.
        entity = try c.decodeIfPresent(String.self, forKey: .entity) ?? Tag.entityName
        id = try c.decode(UUID.self, forKey: .id)
        version = try c.decode(Int.self, forKey: .version)
        serverSeq = try c.decode(Int64.self, forKey: .serverSeq)
        ownerId = try c.decode(UUID.self, forKey: .ownerId)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
        data = try c.decode(JSONObject.self, forKey: .data)
    }
}

public struct SyncChangeDTO: Equatable, Sendable {
    public enum Op: String, Sendable { case upsert, delete }
    public var entity: String
    public var id: UUID
    public var op: Op
    public var baseVersion: Int
    public var data: JSONObject?
    public init(entity: String = Tag.entityName, id: UUID, op: Op, baseVersion: Int, data: JSONObject?) {
        self.entity = entity; self.id = id; self.op = op; self.baseVersion = baseVersion; self.data = data
    }
}

public struct AppliedDTO: Equatable, Sendable {
    public var entity: String
    public var id: UUID
    public var version: Int
    public var serverSeq: Int64
    public init(entity: String = Tag.entityName, id: UUID, version: Int, serverSeq: Int64) {
        self.entity = entity; self.id = id; self.version = version; self.serverSeq = serverSeq
    }
}

public struct PushResultDTO: Equatable, Sendable {
    public var applied: [AppliedDTO]
    public var conflicts: [SyncRecordDTO]
    public init(applied: [AppliedDTO], conflicts: [SyncRecordDTO]) { self.applied = applied; self.conflicts = conflicts }
}

/// Un registro que la persona deja de poder ver (pasó de familiar a personal del otro integrante).
public struct RevokedDTO: Equatable, Sendable {
    public var entity: String
    public var id: UUID
    public init(entity: String = Tag.entityName, id: UUID) { self.entity = entity; self.id = id }
}

public struct ActivityDTO: Equatable, Sendable {
    public var id: UUID
    public var summary: String
    public var createdAt: Date
    public init(id: UUID, summary: String, createdAt: Date) { self.id = id; self.summary = summary; self.createdAt = createdAt }
}

public struct PullResultDTO: Equatable, Sendable {
    public var changes: [SyncRecordDTO]
    public var activity: [ActivityDTO]
    public var revoked: [RevokedDTO]
    public var next: Int64
    public var hasMore: Bool
    public init(changes: [SyncRecordDTO], activity: [ActivityDTO] = [], revoked: [RevokedDTO] = [], next: Int64, hasMore: Bool) {
        self.changes = changes; self.activity = activity; self.revoked = revoked; self.next = next; self.hasMore = hasMore
    }
}

public enum SyncError: Error, Equatable, Sendable {
    case offline
    case unauthorized
    /// El servidor rechazó el lote entero (403). No se reintenta solo.
    case forbidden
    case server
}

/// Frontera con la red. La app la implementa con el cliente generado a partir de `contract/openapi.yaml`.
public protocol SyncTransport: Sendable {
    func push(_ changes: [SyncChangeDTO]) async throws -> PushResultDTO
    func pull(since: Int64, limit: Int) async throws -> PullResultDTO
}
