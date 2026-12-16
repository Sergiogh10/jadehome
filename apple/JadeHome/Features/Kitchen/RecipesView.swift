import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Recetario: búsqueda por nombre, categoría o ingrediente, y favoritas.
struct RecipesView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<Recipe> { $0.deletedAt == nil }, sort: \Recipe.name) private var recetas: [Recipe]
    @Query(filter: #Predicate<RecipeIngredient> { $0.deletedAt == nil }) private var ingredientes: [RecipeIngredient]
    @State private var busqueda = ""
    @State private var soloFavoritas = false
    @State private var nueva = false
    @State private var cargado = false

    private var porReceta: [UUID: [RecipeIngredient]] { Dictionary(grouping: ingredientes, by: \.recipeId) }
    private var visibles: [Recipe] { BusquedaRecetas.filtrar(recetas, texto: busqueda, soloFavoritas: soloFavoritas, ingredientes: porReceta) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Recetas", ambito: .family)
                if !cargado {
                    LoadingState(rows: 3)
                } else if recetas.isEmpty {
                    EmptyState(symbol: "book.closed.fill", title: "Aún no hay recetas", message: "Guarda las que cocináis en casa: con ingredientes, pasos y temporizadores.", actionTitle: "Nueva receta") { nueva = true }
                } else {
                    JadeTextField("Buscar por nombre, categoría o ingrediente", text: $busqueda)
                    HStack(spacing: JadeSpacing.xs) {
                        Chip("Todas", activo: !soloFavoritas) { soloFavoritas = false }
                        Chip("Favoritas", activo: soloFavoritas) { soloFavoritas = true }
                    }
                    if visibles.isEmpty {
                        EmptyState(symbol: "magnifyingglass", title: "Sin resultados", message: "Prueba con otra palabra o quita el filtro de favoritas.")
                    }
                    ForEach(visibles) { r in
                        NavigationLink { RecetaView(receta: r) } label: { FilaReceta(receta: r, ingredientes: porReceta[r.id] ?? []) }.buttonStyle(.plain)
                    }
                    JadeButton("Nueva receta") { nueva = true }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .task { try? await Task.sleep(for: .milliseconds(150)); cargado = true }
        .sheet(isPresented: $nueva) { RecetaSheet(receta: nil) }
    }
}

private struct FilaReceta: View {
    let receta: Recipe
    let ingredientes: [RecipeIngredient]

    var body: some View {
        JadeCard {
            HStack(spacing: JadeSpacing.sm) {
                Image(systemName: "fork.knife").font(.system(size: 22, weight: .bold)).foregroundStyle(JadeColor.ink)
                    .frame(width: 52, height: 52).background(JadeColor.sun, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
                    .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: receta.name).font(.jade(.title3)).foregroundStyle(JadeColor.text).multilineTextAlignment(.leading)
                    Text(verbatim: detalle).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                }
                Spacer(minLength: 0)
                if receta.pendingSync { PendingSyncIcon() }
                if receta.isFavorite { Image(systemName: "heart.fill").foregroundStyle(JadeColor.text).accessibilityLabel("Favorita") }
            }
        }
    }

    private var detalle: String {
        var p: [String] = []
        if let m = receta.totalMinutes { p.append("\(m) min") }
        p.append(String(localized: "\(receta.servings) pers."))
        if let c = receta.categories.first { p.append(c) }
        return p.joined(separator: " · ")
    }
}
