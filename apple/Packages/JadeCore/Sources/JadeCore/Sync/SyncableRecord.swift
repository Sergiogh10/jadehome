import Foundation
import SwiftData

/// Un modelo de SwiftData que viaja por `/sync`. Para añadir una entidad: el `@Model`, esta conformidad y una
/// línea en `SyncRegistry.handlers`.
public protocol SyncableRecord: PersistentModel {
    /// Nombre del tipo en el contrato (`tags`, `shopping_items`…).
    static var entityName: String { get }
    /// Cada modelo escribe su propio predicado: `#Predicate` no admite propiedades genéricas.
    static func predicate(id: UUID) -> Predicate<Self>
    /// Registro vacío para rellenar con lo que llega del servidor.
    static func blank(id: UUID, ownerId: UUID, createdAt: Date) -> Self

    var id: UUID { get }
    var ownerId: UUID { get set }
    var version: Int { get set }
    var serverSeq: Int64 { get set }
    var createdAt: Date { get set }
    var updatedAt: Date { get set }
    var deletedAt: Date? { get set }
    var pendingSync: Bool { get set }
    var conflictData: Data? { get set }

    /// Contenido a enviar (`data`). Los registros siempre familiares no incluyen `scope`.
    func syncPayload() -> JSONObject
    /// Rellena los campos propios desde el `data` recibido.
    func applyPayload(_ data: JSONObject)
}

extension SyncableRecord {
    public var hasConflict: Bool { conflictData != nil }
    public var conflictServerCopy: SyncRecordDTO? {
        conflictData.flatMap { try? SyncCoding.decoder.decode(SyncRecordDTO.self, from: $0) }
    }
}

/// Lo que el motor necesita saber de un registro pendiente.
enum SalidaPendiente {
    /// El registro ya no existe en local: la entrada de la bandeja sobra.
    case huerfano
    /// Tiene un conflicto sin resolver: espera a que la persona elija.
    case enConflicto
    case cambio(SyncChangeDTO, updatedAt: Date)
}

enum Confirmacion { case ausente, editadoDespues, listo }

/// Operaciones del motor sobre un tipo concreto de modelo. El motor solo habla con esta interfaz.
protocol SyncHandler: Sendable {
    var entityName: String { get }
    func pendiente(id: UUID, _ ctx: ModelContext) throws -> SalidaPendiente
    func confirmar(_ aplicado: AppliedDTO, enviado: Date, _ ctx: ModelContext) throws -> Confirmacion
    func marcarConflicto(_ servidor: SyncRecordDTO, _ ctx: ModelContext) throws
    func aplicar(_ r: SyncRecordDTO, _ ctx: ModelContext, _ report: inout SyncReport) throws
    func olvidar(id: UUID, _ ctx: ModelContext) throws
    func mantenerLaMia(id: UUID, _ ctx: ModelContext) throws -> Bool
    func usarLaOtra(id: UUID, _ ctx: ModelContext) throws -> Bool
    func borrarTodo(_ ctx: ModelContext) throws
}

struct Handler<M: SyncableRecord>: SyncHandler {
    var entityName: String { M.entityName }

    private func buscar(_ id: UUID, _ ctx: ModelContext) throws -> M? {
        try ctx.fetch(FetchDescriptor<M>(predicate: M.predicate(id: id))).first
    }

    func pendiente(id: UUID, _ ctx: ModelContext) throws -> SalidaPendiente {
        guard let m = try buscar(id, ctx) else { return .huerfano }
        if m.hasConflict { return .enConflicto }
        let cambio = m.deletedAt != nil
            ? SyncChangeDTO(entity: M.entityName, id: m.id, op: .delete, baseVersion: m.version, data: nil)
            : SyncChangeDTO(entity: M.entityName, id: m.id, op: .upsert, baseVersion: m.version, data: m.syncPayload())
        return .cambio(cambio, updatedAt: m.updatedAt)
    }

    func confirmar(_ aplicado: AppliedDTO, enviado: Date, _ ctx: ModelContext) throws -> Confirmacion {
        guard let m = try buscar(aplicado.id, ctx) else { return .ausente }
        m.version = aplicado.version
        m.serverSeq = aplicado.serverSeq
        // Si la persona editó durante el envío, ese cambio sigue pendiente.
        if m.updatedAt <= enviado {
            m.pendingSync = false
            return .listo
        }
        return .editadoDespues
    }

    func marcarConflicto(_ servidor: SyncRecordDTO, _ ctx: ModelContext) throws {
        guard let m = try buscar(servidor.id, ctx) else { return }
        m.conflictData = try SyncCoding.encoder.encode(servidor)
    }

    func aplicar(_ r: SyncRecordDTO, _ ctx: ModelContext, _ report: inout SyncReport) throws {
        if let m = try buscar(r.id, ctx) {
            if r.version <= m.version && !m.hasConflict { return } // eco de mi propio envío
            if m.pendingSync && r.version > m.version {
                // Cambió en los dos sitios: no se pisa nada, se ofrece elegir.
                m.conflictData = try SyncCoding.encoder.encode(r)
                report.conflicts += 1
            } else {
                copiar(r, en: m)
            }
        } else {
            let m = M.blank(id: r.id, ownerId: r.ownerId, createdAt: r.createdAt)
            copiar(r, en: m)
            ctx.insert(m)
        }
        report.pulled += 1
    }

    private func copiar(_ r: SyncRecordDTO, en m: M) {
        m.ownerId = r.ownerId
        m.applyPayload(r.data)
        m.version = r.version
        m.serverSeq = r.serverSeq
        m.createdAt = r.createdAt
        m.updatedAt = r.updatedAt
        m.deletedAt = r.deletedAt
        m.pendingSync = false
        m.conflictData = nil
    }

    func olvidar(id: UUID, _ ctx: ModelContext) throws {
        for m in try ctx.fetch(FetchDescriptor<M>(predicate: M.predicate(id: id))) { ctx.delete(m) }
    }

    func mantenerLaMia(id: UUID, _ ctx: ModelContext) throws -> Bool {
        guard let m = try buscar(id, ctx), let servidor = m.conflictServerCopy else { return false }
        m.version = servidor.version
        m.serverSeq = servidor.serverSeq
        m.conflictData = nil
        m.pendingSync = true
        m.updatedAt = .now
        return true
    }

    func usarLaOtra(id: UUID, _ ctx: ModelContext) throws -> Bool {
        guard let m = try buscar(id, ctx), let servidor = m.conflictServerCopy else { return false }
        copiar(servidor, en: m)
        return true
    }

    func borrarTodo(_ ctx: ModelContext) throws { try ctx.delete(model: M.self) }
}

/// Entidades que sabe sincronizar esta versión de la app.
enum SyncRegistry {
    static let handlers: [String: any SyncHandler] = {
        let todos: [any SyncHandler] = [Handler<Tag>(), Handler<Store>(), Handler<Product>(), Handler<ShoppingList>(), Handler<ShoppingItem>(), Handler<PantryLocation>(), Handler<PantryItem>(), Handler<PantryMovement>(), Handler<Purchase>(), Handler<Room>(), Handler<TaskList>(), Handler<HomeTask>(), Handler<TaskCompletion>(), Handler<Pet>(), Handler<PetEvent>(), Handler<PetSchedule>(), Handler<Recipe>(), Handler<RecipeIngredient>(), Handler<RecipeStep>(), Handler<MealSlot>(), Handler<MealPlanEntry>(), Handler<FinAccount>(), Handler<FinCategory>(), Handler<FinTransaction>(), Handler<FinRecurringRule>(), Handler<FinBudget>(), Handler<FinGoal>(), Handler<FinGoalContribution>(), Handler<FinValuation>(), Handler<Subscription>(), Handler<SubscriptionPrice>(), Handler<FamContribution>(), Handler<FamLiability>(), Handler<FamInsurance>(), Handler<FamUtility>(), Handler<Wish>(), Handler<WishImage>(), Handler<GiftReservation>(), Handler<Plan>(), Handler<PlanFavorite>(), Handler<PlanCollection>(), Handler<PlanCollectionItem>(), Handler<CountryVisit>(), Handler<CountryPatch>(), Handler<AchievementUnlock>(), Handler<DreamDestination>(), Handler<DreamPref>(), Handler<Trip>(), Handler<ItineraryItem>(), Handler<Booking>(), Handler<PackingItem>(), Handler<TripExperience>(), Handler<EntityLink>()]
        return Dictionary(uniqueKeysWithValues: todos.map { ($0.entityName, $0) })
    }()
}
