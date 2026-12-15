import Foundation

public enum ScopeKind: String, Codable, Sendable, CaseIterable { case personal, family }

public struct TagPayload: Codable, Equatable, Sendable {
    public var name: String
    public var color: String
    public var scope: ScopeKind
    public init(name: String, color: String, scope: ScopeKind) { self.name = name; self.color = color; self.scope = scope }
}

public struct SyncRecordDTO: Codable, Equatable, Sendable {
    public var id: UUID
    public var version: Int
    public var serverSeq: Int64
    public var ownerId: UUID
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var data: TagPayload
    public init(id: UUID, version: Int, serverSeq: Int64, ownerId: UUID, createdAt: Date, updatedAt: Date, deletedAt: Date? = nil, data: TagPayload) {
        self.id = id; self.version = version; self.serverSeq = serverSeq; self.ownerId = ownerId
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.deletedAt = deletedAt; self.data = data
    }
}

public struct SyncChangeDTO: Equatable, Sendable {
    public enum Op: String, Sendable { case upsert, delete }
    public var id: UUID
    public var op: Op
    public var baseVersion: Int
    public var data: TagPayload?
    public init(id: UUID, op: Op, baseVersion: Int, data: TagPayload?) { self.id = id; self.op = op; self.baseVersion = baseVersion; self.data = data }
}

public struct AppliedDTO: Equatable, Sendable {
    public var id: UUID
    public var version: Int
    public var serverSeq: Int64
    public init(id: UUID, version: Int, serverSeq: Int64) { self.id = id; self.version = version; self.serverSeq = serverSeq }
}

public struct PushResultDTO: Equatable, Sendable {
    public var applied: [AppliedDTO]
    public var conflicts: [SyncRecordDTO]
    public init(applied: [AppliedDTO], conflicts: [SyncRecordDTO]) { self.applied = applied; self.conflicts = conflicts }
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
    public var revoked: [UUID]
    public var next: Int64
    public var hasMore: Bool
    public init(changes: [SyncRecordDTO], activity: [ActivityDTO] = [], revoked: [UUID] = [], next: Int64, hasMore: Bool) {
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
