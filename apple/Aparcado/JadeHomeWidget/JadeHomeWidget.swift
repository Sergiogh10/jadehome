import SwiftUI
import WidgetKit
import JadeUI

struct HolaEntry: TimelineEntry {
    let date: Date
    /// Último valor escrito por la app en el App Group; `nil` si no hay grupo o no hay dato.
    let valorGrupo: String?
    let grupoDisponible: Bool
}

struct HolaProvider: TimelineProvider {
    func placeholder(in context: Context) -> HolaEntry {
        HolaEntry(date: .now, valorGrupo: nil, grupoDisponible: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (HolaEntry) -> Void) {
        completion(entrada())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HolaEntry>) -> Void) {
        // Se refresca cada 30 min; basta para comprobar que el widget vive con firma gratuita.
        let siguiente = Date.now.addingTimeInterval(30 * 60)
        completion(Timeline(entries: [entrada()], policy: .after(siguiente)))
    }

    private func entrada() -> HolaEntry {
        HolaEntry(date: .now, valorGrupo: JadeAppGroup.read(), grupoDisponible: JadeAppGroup.isAvailable)
    }
}

struct HolaWidgetView: View {
    let entry: HolaEntry

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xxs) {
            Text("JadeHome").jadeFont(.label)
            Text("Hola, Jade")
                .font(.jade(.title1))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(entry.date, format: .dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "es_ES")))
                .jadeFont(.footnote)
            Spacer(minLength: 0)
            Label(estadoGrupo, systemImage: entry.grupoDisponible ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .jadeFont(.footnote)
        }
        .foregroundStyle(JadeColor.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(JadeColor.lime, for: .widget)
    }

    private var estadoGrupo: String {
        guard entry.grupoDisponible else { return String(localized: "Sin App Group") }
        return entry.valorGrupo.map { String(localized: "Grupo: \($0)") } ?? String(localized: "Grupo vacío")
    }
}

@main
struct JadeHomeWidget: Widget {
    let kind = "JadeHomeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HolaProvider()) { entry in
            HolaWidgetView(entry: entry)
        }
        .configurationDisplayName("Hola, Jade")
        .description("Widget de prueba de la Fase 0.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
