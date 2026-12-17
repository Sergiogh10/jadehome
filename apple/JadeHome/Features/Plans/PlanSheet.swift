import JadeCore
import JadeUI
import SwiftData
import SwiftUI

private let duraciones: [(String, Int)] = [("Un rato", 180), ("Medio día", 360), ("Día entero", 720)]

/// Crear o editar un plan.
struct PlanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var plan: Plan?
    @Query(filter: #Predicate<PlanCollection> { $0.deletedAt == nil }, sort: \PlanCollection.createdAt) private var colecciones: [PlanCollection]
    @Query(filter: #Predicate<PlanCollectionItem> { $0.deletedAt == nil }) private var enColecciones: [PlanCollectionItem]
    @State private var titulo = ""
    @State private var categoria: PlanCategory = .experience
    @State private var presupuesto = ""
    @State private var lugar = ""
    @State private var descripcion = ""
    @State private var minutos: Int?
    @State private var estaciones: Set<Season> = []
    @State private var aviso: LocalizedStringKey?
    @State private var confirmandoBorrado = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(plan == nil ? "Nuevo plan" : "Editar plan").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                JadeTextField("Qué podríamos hacer", text: $titulo, capitalization: .sentences)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(PlanCategory.allCases, id: \.self) { c in Chip(LocalizedStringKey(c.texto), activo: categoria == c) { categoria = c } } }
                JadeTextField("Presupuesto (opcional, 0 si es gratis)", text: $presupuesto, keyboard: .decimalPad)
                JadeTextField("Lugar (opcional)", text: $lugar, capitalization: .sentences)
                JadeTextField("Descripción (opcional)", text: $descripcion, capitalization: .sentences)
                Text("Cuánto dura").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(duraciones, id: \.1) { d in Chip(LocalizedStringKey(d.0), activo: minutos == d.1) { minutos = minutos == d.1 ? nil : d.1 } } }
                Text("Mejor en (nada = todo el año)").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(Season.allCases, id: \.self) { s in Chip(LocalizedStringKey(s.texto), activo: estaciones.contains(s)) { estaciones.formSymmetricDifference([s]) } } }
                if let p = plan, !colecciones.isEmpty {
                    Text("Colecciones").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    FlowLayout(spacing: JadeSpacing.xs) {
                        ForEach(colecciones) { c in Chip(LocalizedStringKey(c.name), activo: enColecciones.contains { $0.collectionId == c.id && $0.planId == p.id }) { try? model.repoPlanes()?.alternar(p, en: c); model.guardadoLocal() } }
                    }
                }
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                if let p = plan {
                    if p.status == .pending {
                        Text("¿Ya lo habéis hecho? Ponedle nota:").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                        FlowLayout(spacing: JadeSpacing.xs) { ForEach(1...5, id: \.self) { n in Chip(LocalizedStringKey(String(repeating: "★", count: n)), activo: false) { try? model.repoPlanes()?.marcarHecho(p, valoracion: n); model.guardadoLocal(); dismiss() } } }
                    } else {
                        JadeButton("Volver a pendiente", variant: .secondary) { try? model.repoPlanes()?.marcarHecho(p, false); model.guardadoLocal(); dismiss() }
                    }
                    JadeButton("Borrar plan", variant: .secondary) { confirmandoBorrado = true }
                }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .confirmationDialog("¿Borrar este plan?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { if let p = plan { try? model.repoPlanes()?.eliminar(p); model.guardadoLocal() }; dismiss() }
            Button("Cancelar", role: .cancel) {}
        }
        .onAppear {
            guard let p = plan else { return }
            titulo = p.title; categoria = p.category; lugar = p.locationName ?? ""; descripcion = p.details ?? ""; minutos = p.durationMinutes; estaciones = Set(p.seasons)
            presupuesto = p.budget.map { $0.formatted().replacingOccurrences(of: "\u{00a0}€", with: "").replacingOccurrences(of: " €", with: "") } ?? ""
        }
    }

    private func guardar() {
        guard !titulo.trimmingCharacters(in: .whitespaces).isEmpty else { aviso = "Ponle un título al plan."; return }
        var importe: Money?
        if !presupuesto.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let m = Money.parse(presupuesto), m.cents >= 0 else { aviso = "No entiendo ese importe. Escríbelo así: 1.234,50"; return }
            importe = m
        }
        func limpio(_ s: String, _ max: Int) -> String? { let t = s.trimmingCharacters(in: .whitespaces); return t.isEmpty ? nil : String(t.prefix(max)) }
        guard let repo = model.repoPlanes() else { return }
        do {
            let p = try plan ?? repo.crear(titulo: titulo, categoria: categoria, presupuesto: importe)
            p.title = limpio(titulo, 120) ?? p.title; p.category = categoria; p.budgetCents = importe?.cents
            p.locationName = limpio(lugar, 120); p.details = limpio(descripcion, 1000); p.durationMinutes = minutos; p.seasons = Season.allCases.filter(estaciones.contains)
            try repo.guardar(p)
            model.guardadoLocal(); dismiss()
        } catch { aviso = "No se ha podido guardar." }
    }
}
