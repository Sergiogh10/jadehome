import JadeCore
import JadeUI
import SwiftUI

extension Estacion {
    var nombre: String {
        switch self { case .spring: String(localized: "Primavera"); case .summer: String(localized: "Verano"); case .autumn: String(localized: "Otoño"); case .winter: String(localized: "Invierno") }
    }
}

extension DreamPriority {
    var texto: LocalizedStringKey {
        switch self { case .low: "Algún día"; case .medium: "Con ganas"; case .high: "El siguiente" }
    }
}

/// Detalles de un destino soñado.
struct DestinoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let destino: DreamDestination
    @State private var region = ""
    @State private var prioridad: DreamPriority = .medium
    @State private var estaciones: Set<Estacion> = []
    @State private var presupuesto = ""
    @State private var notas = ""
    @State private var aviso: LocalizedStringKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Detalles del sueño").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                JadeTextField("Zona o ciudad (opcional)", text: $region, capitalization: .words)
                Text("Prioridad").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(DreamPriority.allCases, id: \.self) { p in Chip(p.texto, activo: prioridad == p) { prioridad = p } } }
                Text("Mejor época").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                FlowLayout(spacing: JadeSpacing.xs) {
                    ForEach(Estacion.allCases, id: \.self) { e in Chip(LocalizedStringKey(e.nombre), activo: estaciones.contains(e)) { estaciones.formSymmetricDifference([e]) } }
                }
                JadeTextField("Presupuesto aproximado (opcional)", text: $presupuesto, keyboard: .decimalPad)
                JadeTextField("Notas (opcional)", text: $notas, capitalization: .sentences)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear {
            region = destino.region ?? ""; prioridad = destino.priority; estaciones = destino.seasons; notas = destino.notes ?? ""
            presupuesto = destino.budget.map { $0.formatted().replacingOccurrences(of: "\u{00a0}€", with: "").replacingOccurrences(of: " €", with: "") } ?? ""
        }
    }

    private func guardar() {
        var importe: Money?
        if !presupuesto.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let m = Money.parse(presupuesto), m.cents >= 0 else { aviso = "No entiendo ese importe. Escríbelo así: 1.234,50"; return }
            importe = m
        }
        do {
            try model.repoPasaporte()?.detallar(destino, region: region, prioridad: prioridad, estaciones: estaciones, presupuesto: importe, notas: notas)
            model.guardadoLocal()
            dismiss()
        } catch { aviso = "No se ha podido guardar." }
    }
}
