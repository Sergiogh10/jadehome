import JadeCore
import JadeUI
import SwiftData
import SwiftUI

extension AppModel {
    @MainActor func repoPlanes() -> PlanesRepository? {
        guard let id = yoId else { return nil }
        return PlanesRepository(context: container.mainContext, currentUserId: id)
    }
}

extension PlanCategory {
    var texto: String {
        switch self {
        case .restaurants: String(localized: "Restaurantes"); case .food: String(localized: "Comida"); case .cinema: String(localized: "Cine"); case .series: String(localized: "Series")
        case .culture: String(localized: "Cultura"); case .nature: String(localized: "Naturaleza"); case .adventure: String(localized: "Aventura"); case .sport: String(localized: "Deporte")
        case .diving: String(localized: "Buceo"); case .getaway: String(localized: "Escapada"); case .wellness: String(localized: "Bienestar"); case .experience: String(localized: "Experiencia")
        case .at_home: String(localized: "En casa")
        }
    }
    var simbolo: String {
        switch self {
        case .restaurants: "fork.knife"; case .food: "takeoutbag.and.cup.and.straw.fill"; case .cinema: "film"; case .series: "tv"; case .culture: "building.columns.fill"
        case .nature: "leaf.fill"; case .adventure: "mountain.2.fill"; case .sport: "figure.run"; case .diving: "water.waves"; case .getaway: "car.fill"
        case .wellness: "heart.fill"; case .experience: "sparkles"; case .at_home: "house.fill"
        }
    }
}

extension Season {
    var texto: String {
        switch self { case .spring: String(localized: "Primavera"); case .summer: String(localized: "Verano"); case .autumn: String(localized: "Otoño"); case .winter: String(localized: "Invierno") }
    }
}

private enum PestanaPlanes: CaseIterable {
    case pendientes, coincidencias, hechos
    var titulo: LocalizedStringKey { switch self { case .pendientes: "Pendientes"; case .coincidencias: "Coincidencias"; case .hechos: "Hechos" } }
}

/// Planes en pareja: favoritos, coincidencias, colecciones, filtro por categoría y «¿Qué hacemos hoy?».
struct PlanesView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<Plan> { $0.deletedAt == nil }, sort: \Plan.createdAt, order: .reverse) private var planes: [Plan]
    @Query(filter: #Predicate<PlanFavorite> { $0.deletedAt == nil }) private var favoritos: [PlanFavorite]
    @Query(filter: #Predicate<PlanCollection> { $0.deletedAt == nil }, sort: \PlanCollection.createdAt) private var colecciones: [PlanCollection]
    @Query(filter: #Predicate<PlanCollectionItem> { $0.deletedAt == nil }) private var enColecciones: [PlanCollectionItem]
    @State private var pestana: PestanaPlanes = .pendientes
    @State private var categoria: PlanCategory?
    @State private var coleccion: PlanCollection?
    @State private var creando = false
    @State private var editando: Plan?
    @State private var dado = false
    @State private var nuevaColeccion = false
    @State private var nombreColeccion = ""

    private var comunes: Set<UUID> { Planes.coincidencias(favoritos) }
    private func esMio(_ p: Plan) -> Bool { favoritos.contains { $0.planId == p.id && $0.ownerId == model.yoId } }
    private var lista: [Plan] {
        planes.filter { p in
            switch pestana {
            case .pendientes: guard p.status == .pending else { return false }
            case .coincidencias: guard p.status == .pending, comunes.contains(p.id) else { return false }
            case .hechos: guard p.status == .done else { return false }
            }
            if let categoria, p.category != categoria { return false }
            if let coleccion, !enColecciones.contains(where: { $0.collectionId == coleccion.id && $0.planId == p.id }) { return false }
            return true
        }
    }
    private var usadas: [PlanCategory] { PlanCategory.allCases.filter { c in planes.contains { $0.category == c } } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Planes", ambito: .family)
                if planes.isEmpty {
                    EmptyState(symbol: "dice", title: "Sin planes todavía", message: "Apunta ideas para los dos y deja que el dado elija.", actionTitle: "Añadir plan") { creando = true }
                } else {
                    JadeButton("¿Qué hacemos hoy?") { dado = true }
                    FlowLayout(spacing: JadeSpacing.xs) { ForEach(PestanaPlanes.allCases, id: \.self) { p in Chip(p.titulo, activo: pestana == p) { pestana = p } } }
                    if usadas.count > 1 {
                        FlowLayout(spacing: JadeSpacing.xs) { ForEach(usadas, id: \.self) { c in Chip(LocalizedStringKey(c.texto), activo: categoria == c) { categoria = categoria == c ? nil : c } } }
                    }
                    FlowLayout(spacing: JadeSpacing.xs) {
                        ForEach(colecciones) { c in Chip(LocalizedStringKey("▤ \(c.name)"), activo: coleccion?.id == c.id) { coleccion = coleccion?.id == c.id ? nil : c } }
                        Chip("+ Colección", activo: false) { nuevaColeccion = true }
                    }
                    if let c = coleccion {
                        Button("Borrar la colección «\(c.name)»") { try? model.repoPlanes()?.eliminar(c); coleccion = nil; model.guardadoLocal() }
                            .font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary).frame(minHeight: JadeMetrics.minTapTarget)
                    }
                    if lista.isEmpty {
                        Text("Nada en este apartado.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                    } else {
                        ForEach(lista) { p in fila(p) }
                    }
                    JadeButton("Añadir plan", variant: .secondary) { creando = true }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .sheet(isPresented: $creando) { PlanSheet() }
        .sheet(item: $editando) { p in PlanSheet(plan: p) }
        .fullScreenCover(isPresented: $dado) { DadoView() }
        .alert("Nueva colección", isPresented: $nuevaColeccion) {
            TextField("Días de lluvia", text: $nombreColeccion)
            Button("Crear") { _ = try? model.repoPlanes()?.crearColeccion(nombreColeccion); nombreColeccion = ""; model.guardadoLocal() }
            Button("Cancelar", role: .cancel) { nombreColeccion = "" }
        }
    }

    private func fila(_ p: Plan) -> some View {
        JadeCard(action: { editando = p }) {
            HStack(spacing: JadeSpacing.sm) {
                Image(systemName: p.category.simbolo).font(.system(size: 20, weight: .bold)).foregroundStyle(JadeColor.ink)
                    .frame(width: 48, height: 48).background(comunes.contains(p.id) ? JadeColor.rose : JadeColor.sand, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
                    .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: p.title).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).lineLimit(2)
                    Text(verbatim: [p.category.texto, p.budget.map { model.dinero($0) }, p.locationName, p.rating.map { String(repeating: "★", count: $0) }, comunes.contains(p.id) ? String(localized: "os apetece a los dos") : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                Button { try? model.repoPlanes()?.alternarFavorito(p); model.guardadoLocal() } label: {
                    Image(systemName: esMio(p) ? "heart.fill" : "heart").font(.system(size: 20, weight: .bold)).foregroundStyle(esMio(p) ? JadeColor.danger : JadeColor.textSecondary)
                        .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(esMio(p) ? "Quitar de mis favoritos" : "Marcar como favorito")
            }
        }
    }
}
