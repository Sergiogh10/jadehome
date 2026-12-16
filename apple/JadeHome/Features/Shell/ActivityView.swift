import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Centro de actividad familiar: lo que ha pasado en casa, agrupado por día.
/// El servidor solo manda lo familiar: nada personal ni regalos secretos llega hasta aquí.
struct ActivityView: View {
    @Query(sort: \ActivityEntry.createdAt, order: .reverse) private var entradas: [ActivityEntry]
    @Environment(AppModel.self) private var model

    private var porDia: [(dia: Date, items: [ActivityEntry])] {
        let cal = Calendar.jade
        return Dictionary(grouping: entradas) { cal.startOfDay(for: $0.createdAt) }.map { ($0.key, $0.value) }.sorted { $0.0 > $1.0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Actividad", ambito: .family)
                if entradas.isEmpty {
                    EmptyState(symbol: "clock.arrow.circlepath", title: "Aún no ha pasado nada", message: "Cuando uno de los dos añada algo a la compra, complete una tarea o cuide de Jade, lo verás aquí.")
                }
                ForEach(porDia, id: \.dia) { grupo in
                    VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                        Text(verbatim: titulo(grupo.dia)).font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                        JadeCard {
                            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                                ForEach(grupo.items) { FilaActividad(entrada: $0) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
    }

    private func titulo(_ d: Date) -> String {
        let cal = Calendar.jade
        if cal.isDateInToday(d) { return String(localized: "HOY") }
        if cal.isDateInYesterday(d) { return String(localized: "AYER") }
        return d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Regional.locale)).uppercased()
    }
}
