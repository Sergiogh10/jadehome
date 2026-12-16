import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Ficha de la receta: ingredientes ajustables por comensales, disponibilidad en la despensa y pasos (lienzo «Receta»).
struct RecetaView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let receta: Recipe
    @Query(filter: #Predicate<RecipeIngredient> { $0.deletedAt == nil }, sort: \RecipeIngredient.position) private var todosIngredientes: [RecipeIngredient]
    @Query(filter: #Predicate<RecipeStep> { $0.deletedAt == nil }, sort: \RecipeStep.position) private var todosPasos: [RecipeStep]
    @Query(filter: #Predicate<PantryItem> { $0.deletedAt == nil }) private var despensa: [PantryItem]
    @State private var comensales = 2
    @State private var editando = false
    @State private var aviso: String?
    @State private var cocinando: CookRequest?

    struct CookRequest: Identifiable { let id = UUID(); let entrada: MealPlanEntry? }

    private var ingredientes: [RecipeIngredient] { todosIngredientes.filter { $0.recipeId == receta.id } }
    private var pasos: [RecipeStep] { todosPasos.filter { $0.recipeId == receta.id } }
    private func necesita(_ i: RecipeIngredient) -> Double? { i.quantity.map { Escalado.cantidad($0, base: receta.servings, comensales: comensales) } }
    private func estado(_ i: RecipeIngredient) -> Disponibilidad { Disponibilidad.de(i, necesita: necesita(i), despensa: despensa) }
    private var faltan: Int { ingredientes.filter { !$0.optional && (estado($0).cuentaComoFalta) }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Receta", ambito: .family)
                cabecera
                datos
                seccionIngredientes
                seccionPasos
                if !receta.categories.isEmpty { etiquetas }
                JadeButton("Cocinar ahora") { cocinarAhora() }.disabled(pasos.isEmpty)
                if pasos.isEmpty { Text("Añade pasos a la receta para cocinar paso a paso.").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary) }
                JadeButton("Editar receta", variant: .secondary) { editando = true }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { comensales = receta.servings }
        .sheet(isPresented: $editando, onDismiss: { if receta.deletedAt != nil { dismiss() } }) { RecetaSheet(receta: receta) }
        .fullScreenCover(item: $cocinando) { c in CookModeView(receta: receta, entrada: c.entrada) }
        .overlay(alignment: .bottom) { if let aviso { JadeToast(LocalizedStringKey(aviso)).padding(.bottom, 100) } }
    }

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            HStack(alignment: .top) {
                Text(verbatim: receta.name).font(.custom(JadeFontFamily.bricolage, size: 32, relativeTo: .title).weight(.heavy)).foregroundStyle(JadeColor.text)
                Spacer()
                Button { try? model.repoRecetas()?.alternarFavorita(receta); model.actualizarPendientes(); model.pedirSync() } label: {
                    Image(systemName: receta.isFavorite ? "heart.fill" : "heart").font(.system(size: 20, weight: .bold)).foregroundStyle(JadeColor.ink)
                        .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                        .background(receta.isFavorite ? JadeColor.rose : JadeColor.surface, in: Circle())
                        .overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                }
                .accessibilityLabel("Favorita").accessibilityAddTraits(receta.isFavorite ? .isSelected : [])
            }
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { n in
                    Button { try? model.repoRecetas()?.valorar(receta, receta.rating == n ? nil : n); model.actualizarPendientes(); model.pedirSync() } label: {
                        Image(systemName: (receta.rating ?? 0) >= n ? "star.fill" : "star").foregroundStyle(JadeColor.text).frame(width: 32, height: JadeMetrics.minTapTarget)
                    }
                    .accessibilityLabel("Valorar con \(n)")
                }
                if let o = receta.source, !o.isEmpty { Text(verbatim: o).font(.jade(.callout)).italic().foregroundStyle(JadeColor.textSecondary).padding(.leading, 6) }
            }
        }
    }

    private var datos: some View {
        HStack(spacing: JadeSpacing.xs) {
            dato(receta.prepMinutes.map { "\($0) min" } ?? "—", "preparación")
            dato(receta.cookMinutes.map { "\($0) min" } ?? "—", "cocción")
            dato(receta.difficulty.titulo, "dificultad")
        }
    }

    private func dato(_ valor: LocalizedStringKey, _ etiqueta: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(valor).font(.jade(.title3)).foregroundStyle(JadeColor.text)
            Text(etiqueta).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, JadeSpacing.xs)
        .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusCard))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusCard).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
    }

    private var seccionIngredientes: some View {
        JadeCard {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                HStack {
                    Text("Ingredientes").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                    Spacer()
                    ComensalesStepper(valor: $comensales)
                }
                if ingredientes.isEmpty { Text("Esta receta aún no tiene ingredientes.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary) }
                ForEach(ingredientes) { i in
                    HStack(spacing: JadeSpacing.xs) {
                        marca(estado(i))
                        Text(verbatim: i.name + (i.optional ? " (opcional)" : "")).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                        Spacer()
                        Text(verbatim: Escalado.etiqueta(i, base: receta.servings, comensales: comensales)).font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text)
                    }
                    .frame(minHeight: 36)
                    .accessibilityElement(children: .combine)
                }
                if faltan > 0 {
                    JadeButton(faltan == 1 ? "Añadir el que falta a la compra" : "Añadir los \(faltan) que faltan a la compra") { anadirFaltantes() }
                }
            }
        }
    }

    private func marca(_ e: Disponibilidad) -> some View {
        let (simbolo, color): (String, Color) = switch e {
        case .hay: ("checkmark", JadeColor.lime)
        case .poco, .falta: ("exclamationmark", JadeColor.sun)
        case .sinEnlace: ("minus", JadeColor.surface)
        }
        return Image(systemName: simbolo).font(.system(size: 11, weight: .heavy)).foregroundStyle(JadeColor.ink)
            .frame(width: 22, height: 22).background(color, in: Circle())
            .overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            .accessibilityLabel(Self.descripcion(e))
    }

    private static func descripcion(_ e: Disponibilidad) -> LocalizedStringKey {
        switch e { case .hay: "Hay en casa"; case .poco: "Queda poco"; case .falta: "Falta"; case .sinEnlace: "Sin comprobar" }
    }

    private var seccionPasos: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("Pasos").font(.jade(.title2)).foregroundStyle(JadeColor.text)
            if pasos.isEmpty { Text("Esta receta aún no tiene pasos.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary) }
            ForEach(Array(pasos.enumerated()), id: \.element.id) { n, p in
                HStack(alignment: .top, spacing: JadeSpacing.sm) {
                    Text("\(n + 1)").font(.jade(.bodyStrong)).foregroundStyle(JadeColor.ink).frame(width: 34, height: 34)
                        .background(JadeColor.lime, in: Circle()).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: p.text).font(.jade(.body)).foregroundStyle(JadeColor.text).padding(.top, 5)
                        if let s = p.timerSeconds { Label(Self.duracion(s), systemImage: "timer").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary) }
                    }
                }
            }
        }
    }

    static func duracion(_ segundos: Int) -> String {
        let m = segundos / 60, s = segundos % 60
        return s == 0 ? "\(m) min" : String(format: "%d:%02d", m, s)
    }

    private var etiquetas: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(receta.categories, id: \.self) { c in
                    Text(verbatim: c).font(.jade(.footnote)).foregroundStyle(JadeColor.text).padding(.horizontal, 10).padding(.vertical, 4)
                        .background(JadeColor.surface, in: Capsule()).overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: 1.5) }
                }
            }
        }
    }

    /// Apunta la receta en el menú de hoy (para poder descontar de la despensa al terminar) y abre el modo cocina.
    private func cocinarAhora() {
        guard let menu = model.repoMenu() else { return }
        guard let e = try? menu.cocinarAhora(receta: receta, comensales: comensales) else {
            aviso = String(localized: "Hoy ya tienes el menú completo. Libera un hueco o cocina desde el menú.")
            Task { try? await Task.sleep(for: .seconds(3)); aviso = nil }
            return
        }
        model.actualizarPendientes(); model.pedirSync()
        cocinando = CookRequest(entrada: e)
    }

    private func anadirFaltantes() {
        guard let r = model.repoRecetas() else { return }
        let n = (try? r.anadirFaltantesALaCompra(receta, comensales: comensales, despensa: despensa)) ?? 0
        model.actualizarPendientes(); model.pedirSync()
        aviso = n == 1 ? String(localized: "1 ingrediente añadido a la compra") : String(localized: "\(n) ingredientes añadidos a la compra")
        Task { try? await Task.sleep(for: .seconds(2.5)); aviso = nil }
    }
}
