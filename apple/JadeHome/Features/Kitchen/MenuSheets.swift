import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Elegir qué se come en un hueco del menú: una receta del recetario o un texto libre («Cena fuera», «Sobras»).
struct ElegirComidaSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let hueco: MenuView.Hueco
    let recetas: [Recipe]
    @State private var busqueda = ""
    @State private var libre = ""
    @State private var comensales = 2

    private var visibles: [Recipe] {
        BusquedaRecetas.filtrar(recetas, texto: busqueda, soloFavoritas: false).sorted { ($0.isFavorite ? 0 : 1, $0.name) < ($1.isFavorite ? 0 : 1, $1.name) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(verbatim: "\(hueco.momento.name) · \(hueco.dia.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Locale(identifier: "es_ES"))))")
                    .font(.jade(.title2)).foregroundStyle(JadeColor.text)
                HStack {
                    Text("Comensales").font(.jade(.body)).foregroundStyle(JadeColor.text)
                    Spacer()
                    ComensalesStepper(valor: $comensales)
                }
                if recetas.isEmpty {
                    EmptyState(symbol: "book.closed.fill", title: "No hay recetas", message: "Guarda alguna en el recetario o escribe abajo lo que vais a comer.")
                } else {
                    JadeTextField("Buscar receta", text: $busqueda)
                    ForEach(visibles) { r in
                        Button { poner(r) } label: {
                            JadeCard {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: r.name).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).multilineTextAlignment(.leading)
                                        Text(verbatim: [r.totalMinutes.map { "\($0) min" }, String(localized: "\(r.servings) pers.")].compactMap { $0 }.joined(separator: " · ")).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                                    }
                                    Spacer()
                                    if r.isFavorite { Image(systemName: "heart.fill").foregroundStyle(JadeColor.text) }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("O algo sin receta").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                JadeTextField("Cena fuera, sobras, pizza…", text: $libre, capitalization: .sentences)
                JadeButton("Poner en el menú", variant: .secondary) { ponerLibre() }.disabled(libre.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
    }

    private func poner(_ r: Recipe) {
        _ = try? model.repoMenu()?.asignar(dia: hueco.dia, momento: hueco.momento, receta: r, comensales: comensales)
        model.actualizarPendientes(); model.pedirSync(); dismiss()
    }

    private func ponerLibre() {
        _ = try? model.repoMenu()?.asignar(dia: hueco.dia, momento: hueco.momento, textoLibre: libre, comensales: comensales)
        model.actualizarPendientes(); model.pedirSync(); dismiss()
    }
}

/// Una comida ya puesta en el menú: cambiar comensales, abrir la receta, marcarla como cocinada o quitarla.
struct ComidaSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let entrada: MealPlanEntry
    let receta: Recipe?
    @Query(filter: #Predicate<RecipeIngredient> { $0.deletedAt == nil }, sort: \RecipeIngredient.position) private var ingredientes: [RecipeIngredient]
    @Query(filter: #Predicate<PantryItem> { $0.deletedAt == nil }) private var despensa: [PantryItem]
    @Query(filter: #Predicate<Product> { $0.deletedAt == nil }) private var productos: [Product]
    @State private var comensales = 2
    @State private var descontando = false
    @State private var cocinando = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(verbatim: receta?.name ?? entrada.freeText ?? String(localized: "Receta borrada")).font(.jade(.title1)).foregroundStyle(JadeColor.text)
                if entrada.cookedAt != nil { Text("Ya está cocinada.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary) }
                HStack {
                    Text("Comensales").font(.jade(.body)).foregroundStyle(JadeColor.text)
                    Spacer()
                    ComensalesStepper(valor: $comensales)
                }
                if let receta {
                    NavigationLink { RecetaView(receta: receta) } label: { Text("Ver la receta").font(.jade(.bodyStrong)).foregroundStyle(JadeColor.jadeDeep).frame(minHeight: JadeMetrics.minTapTarget) }
                    if entrada.cookedAt == nil {
                        JadeButton("Cocinar ahora") { cocinando = true }
                        JadeButton("Ya está cocinada", variant: .secondary) { descontando = true }
                    }
                } else if entrada.cookedAt == nil && entrada.recipeId == nil {
                    JadeButton("Marcar como cocinada") { descontando = true }
                }
                JadeButton("Quitar del menú", variant: .secondary) {
                    try? model.repoMenu()?.quitar(entrada); model.actualizarPendientes(); model.pedirSync(); dismiss()
                }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.medium, .large])
        .onAppear { comensales = entrada.servings }
        .onChange(of: comensales) { _, n in
            guard n != entrada.servings else { return }
            try? model.repoMenu()?.cambiarComensales(entrada, n); model.actualizarPendientes(); model.pedirSync()
        }
        .fullScreenCover(isPresented: $cocinando, onDismiss: { if entrada.cookedAt != nil { dismiss() } }) {
            if let receta { CookModeView(receta: receta, entrada: entrada) }
        }
        .sheet(isPresented: $descontando) {
            DescontarSheet(entrada: entrada, titulo: receta?.name ?? entrada.freeText ?? "", lineas: propuesta) { dismiss() }
        }
    }

    private var propuesta: [LineaConsumo] {
        guard let receta else { return [] }
        return PropuestaCocinado.lineas(receta: receta, ingredientes: ingredientes.filter { $0.recipeId == receta.id }, comensales: entrada.servings, despensa: despensa, productos: productos)
    }
}

/// Activar o apagar los momentos del día y crear los propios («Merienda»…).
struct MomentosSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let momentos: [MealSlot]
    @State private var nuevo = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Momentos del día").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                Text("Los que estén activos aparecen cada día en el menú.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                ForEach(momentos) { m in
                    JadeCard {
                        Toggle(isOn: Binding(get: { m.enabled }, set: { v in try? model.repoMenu()?.activar(m, v); model.actualizarPendientes(); model.pedirSync() })) {
                            Text(verbatim: m.name).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                        }
                        .tint(JadeColor.jadeDeep).frame(minHeight: JadeMetrics.minTapTarget)
                    }
                }
                JadeTextField("Otro momento (Merienda, Brunch…)", text: $nuevo, capitalization: .sentences)
                JadeButton("Añadir momento", variant: .secondary) {
                    _ = try? model.repoMenu()?.nuevoMomento(nuevo); nuevo = ""; model.actualizarPendientes(); model.pedirSync()
                }
                .disabled(nuevo.trimmingCharacters(in: .whitespaces).isEmpty)
                JadeButton("Listo") { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.medium, .large])
    }
}
