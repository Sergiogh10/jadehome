import JadeCore
import JadeUI
import SwiftUI

/// Crear o editar una receta: datos, ingredientes (enlazados al catálogo por nombre) y pasos con temporizador opcional.
struct RecetaSheet: View {
    private struct FilaIngrediente: Identifiable {
        let id = UUID()
        var existente: UUID?
        var nombre = ""
        var cantidad = ""
        var unidad = ""
        var opcional = false
    }
    private struct FilaPaso: Identifiable {
        let id = UUID()
        var existente: UUID?
        var texto = ""
        var minutos = ""
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let receta: Recipe?

    @State private var nombre = ""
    @State private var comensales = 2
    @State private var preparacion = ""
    @State private var coccion = ""
    @State private var dificultad: Difficulty = .easy
    @State private var categorias = ""
    @State private var origen = ""
    @State private var ingredientes: [FilaIngrediente] = []
    @State private var pasos: [FilaPaso] = []
    @State private var confirmarBorrado = false

    private var valida: Bool { !nombre.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(receta == nil ? "Nueva receta" : "Editar receta").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                JadeTextField("Nombre de la receta", text: $nombre, capitalization: .sentences)
                HStack {
                    Text("Comensales").font(.jade(.body)).foregroundStyle(JadeColor.text)
                    Spacer()
                    ComensalesStepper(valor: $comensales, maximo: 30)
                }
                HStack(spacing: JadeSpacing.xs) {
                    JadeTextField("Preparación (min)", text: $preparacion, keyboard: .numberPad)
                    JadeTextField("Cocción (min)", text: $coccion, keyboard: .numberPad)
                }
                VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                    Text("Dificultad").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    HStack(spacing: JadeSpacing.xs) { ForEach(Difficulty.allCases, id: \.self) { d in Chip(d.titulo, activo: dificultad == d) { dificultad = d } } }
                }
                JadeTextField("Categorías, separadas por comas", text: $categorias, capitalization: .sentences)
                JadeTextField("De dónde viene (opcional)", text: $origen, capitalization: .sentences)
                seccionIngredientes
                seccionPasos
                JadeButton("Guardar") { guardar() }.disabled(!valida)
                if receta != nil { JadeButton("Borrar receta", variant: .secondary) { confirmarBorrado = true } }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear(perform: cargar)
        .confirmationDialog("¿Borrar esta receta?", isPresented: $confirmarBorrado, titleVisibility: .visible) {
            Button("Borrar receta", role: .destructive) { borrar() }
        } message: { Text("Se borra para los dos. Las comidas del menú que la usan se quedarán sin receta.") }
    }

    private var seccionIngredientes: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("Ingredientes").font(.jade(.title3)).foregroundStyle(JadeColor.text)
            Text("Cantidades para los comensales de arriba. Se enlazan con tus productos por nombre.").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
            ForEach($ingredientes) { $f in
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        JadeTextField("Ingrediente", text: $f.nombre, capitalization: .sentences)
                        Button { ingredientes.removeAll { $0.id == f.id } } label: { Image(systemName: "minus.circle.fill").foregroundStyle(JadeColor.textSecondary).frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget) }
                            .accessibilityLabel("Quitar ingrediente")
                    }
                    HStack(spacing: 6) {
                        JadeTextField("Cantidad", text: $f.cantidad, keyboard: .decimalPad)
                        JadeTextField("Unidad", text: $f.unidad)
                    }
                    Toggle("Opcional", isOn: $f.opcional).font(.jade(.callout)).tint(JadeColor.jadeDeep)
                }
                .padding(JadeSpacing.xs).background(JadeColor.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: JadeMetrics.radiusCard))
            }
            JadeButton("Añadir ingrediente", variant: .secondary) { ingredientes.append(FilaIngrediente()) }
        }
    }

    private var seccionPasos: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("Pasos").font(.jade(.title3)).foregroundStyle(JadeColor.text)
            ForEach($pasos) { $f in
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        JadeTextField("Qué hay que hacer", text: $f.texto, capitalization: .sentences)
                        Button { pasos.removeAll { $0.id == f.id } } label: { Image(systemName: "minus.circle.fill").foregroundStyle(JadeColor.textSecondary).frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget) }
                            .accessibilityLabel("Quitar paso")
                    }
                    JadeTextField("Temporizador en minutos (opcional)", text: $f.minutos, keyboard: .numberPad)
                }
                .padding(JadeSpacing.xs).background(JadeColor.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: JadeMetrics.radiusCard))
            }
            JadeButton("Añadir paso", variant: .secondary) { pasos.append(FilaPaso()) }
        }
    }

    private func cargar() {
        guard let r = receta, nombre.isEmpty, ingredientes.isEmpty, pasos.isEmpty, let repo = model.repoRecetas() else { return }
        nombre = r.name; comensales = r.servings; dificultad = r.difficulty
        preparacion = r.prepMinutes.map(String.init) ?? ""; coccion = r.cookMinutes.map(String.init) ?? ""
        categorias = r.categories.joined(separator: ", "); origen = r.source ?? ""
        ingredientes = ((try? repo.ingredientes(de: r)) ?? []).map { FilaIngrediente(existente: $0.id, nombre: $0.name, cantidad: texto($0.quantity), unidad: $0.unit ?? "", opcional: $0.optional) }
        pasos = ((try? repo.pasos(de: r)) ?? []).map { FilaPaso(existente: $0.id, texto: $0.text, minutos: $0.timerSeconds.map { String(max(1, $0 / 60)) } ?? "") }
    }

    private func guardar() {
        guard let repo = model.repoRecetas() else { return }
        var d = DatosReceta(nombre: nombre)
        d.comensales = comensales
        d.preparacion = Int(preparacion); d.coccion = Int(coccion)
        d.dificultad = dificultad
        d.categorias = categorias.split(separator: ",").map(String.init)
        d.origen = origen.trimmingCharacters(in: .whitespaces)
        d.ingredientes = ingredientes.map {
            var i = DatosIngrediente(id: $0.existente, nombre: $0.nombre, cantidad: numero($0.cantidad), unidad: $0.unidad.trimmingCharacters(in: .whitespaces))
            i.opcional = $0.opcional
            return i
        }
        d.pasos = pasos.map { DatosPaso(id: $0.existente, texto: $0.texto, temporizadorSegundos: Int($0.minutos).map { $0 * 60 }) }
        _ = try? repo.guardar(d, en: receta)
        model.actualizarPendientes(); model.pedirSync()
        dismiss()
    }

    private func borrar() {
        guard let receta, let repo = model.repoRecetas() else { return }
        try? repo.borrar(receta: receta)
        model.actualizarPendientes(); model.pedirSync()
        dismiss()
    }
}
