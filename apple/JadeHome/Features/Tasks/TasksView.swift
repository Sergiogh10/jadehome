import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Tareas del hogar: vistas Hoy, Semana, Por persona y Por estancia. Mezcla lo personal (solo tuyo) y lo familiar.
struct TasksView: View {
    enum Vista: String, CaseIterable, Identifiable {
        case hoy, semana, persona, estancia
        var id: String { rawValue }
        var titulo: LocalizedStringKey {
            switch self { case .hoy: "Hoy"; case .semana: "Semana"; case .persona: "Por persona"; case .estancia: "Por estancia" }
        }
    }

    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<HomeTask> { $0.deletedAt == nil && $0.parentId == nil }) private var tareas: [HomeTask]
    @Query(filter: #Predicate<HomeTask> { $0.deletedAt == nil && $0.parentId != nil }) private var subtareas: [HomeTask]
    @Query(filter: #Predicate<Room> { $0.deletedAt == nil }, sort: \Room.name) private var estancias: [Room]
    @State private var vista: Vista = .hoy
    @State private var editando: HomeTask?
    @State private var nueva = false
    @State private var cargado = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Tareas", ambito: nil)
                if !cargado {
                    LoadingState(rows: 3)
                } else if tareas.isEmpty {
                    EmptyState(symbol: "checklist", title: "No hay tareas", message: "Crea la primera: puede ser tuya o de la casa, y repetirse cada semana.", actionTitle: "Nueva tarea") { nueva = true }
                } else {
                    selector
                    contenido
                    JadeButton("Nueva tarea") { nueva = true }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .task { try? await Task.sleep(for: .milliseconds(150)); cargado = true }
        .sheet(isPresented: $nueva) { TareaSheet(tarea: nil, estancias: estancias) }
        .sheet(item: $editando) { t in TareaSheet(tarea: t, estancias: estancias) }
    }

    private var selector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JadeSpacing.xs) {
                ForEach(Vista.allCases) { v in
                    Button { vista = v } label: {
                        Text(v.titulo).font(.jade(.label)).foregroundStyle(JadeColor.ink)
                            .padding(.horizontal, JadeSpacing.sm).frame(minHeight: JadeMetrics.minTapTarget)
                            .background(vista == v ? JadeColor.lime : JadeColor.surface, in: Capsule())
                            .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                    }
                    .accessibilityAddTraits(vista == v ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder private var contenido: some View {
        switch vista {
        case .hoy: lista(VistasTareas.hoy(tareas), vacio: "Nada para hoy. Disfruta.")
        case .semana: lista(VistasTareas.semana(tareas), vacio: "No hay nada pendiente esta semana.")
        case .persona:
            let grupos = VistasTareas.porPersona(tareas, integrantes: model.integrantes.compactMap { UUID(uuidString: $0.id) })
            let orden: [UUID?] = model.integrantes.compactMap { UUID(uuidString: $0.id) } + [nil]
            ForEach(Array(orden.enumerated()), id: \.offset) { _, quien in
                if let ts = grupos[quien], !ts.isEmpty { grupo(quien.flatMap { model.nombre(de: $0) } ?? String(localized: "Sin asignar"), ts) }
            }
            if grupos.isEmpty { Text("No hay tareas pendientes.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary) }
        case .estancia:
            let grupos = VistasTareas.porEstancia(tareas)
            ForEach(estancias) { r in if let ts = grupos[r.id], !ts.isEmpty { grupo(r.name, ts) } }
            if let ts = grupos[nil], !ts.isEmpty { grupo(String(localized: "Sin estancia"), ts) }
            if grupos.isEmpty { Text("No hay tareas pendientes.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary) }
        }
    }

    private func lista(_ ts: [HomeTask], vacio: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            if ts.isEmpty { EmptyState(symbol: "checkmark.circle", title: vacio, message: "Las tareas con fecha aparecerán aquí.") }
            ForEach(ts) { t in FilaTarea(tarea: t, subtareas: subtareas.filter { $0.parentId == t.id }, estancia: estancias.first { $0.id == t.roomId }) { editando = t } }
        }
    }

    private func grupo(_ titulo: String, _ ts: [HomeTask]) -> some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text(verbatim: titulo.uppercased()).font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
            ForEach(ts) { t in FilaTarea(tarea: t, subtareas: subtareas.filter { $0.parentId == t.id }, estancia: estancias.first { $0.id == t.roomId }) { editando = t } }
        }
    }
}

private struct FilaTarea: View {
    @Environment(AppModel.self) private var model
    let tarea: HomeTask
    let subtareas: [HomeTask]
    let estancia: Room?
    let abrir: () -> Void

    private var dias: Int? {
        guard let d = tarea.dueDay else { return nil }
        let cal = Calendar.jade
        return cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: d).day
    }

    var body: some View {
        HStack(spacing: JadeSpacing.sm) {
            Button(action: completar) {
                Image(systemName: tarea.isDone ? "checkmark.circle.fill" : "circle").font(.system(size: 28, weight: .semibold)).foregroundStyle(JadeColor.text)
                    .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
            }
            .accessibilityLabel(tarea.isDone ? "Reabrir \(tarea.title)" : "Completar \(tarea.title)")
            Button(action: abrir) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(verbatim: tarea.title).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                        if tarea.isRecurring { Image(systemName: "repeat").font(.system(size: 12, weight: .bold)).foregroundStyle(JadeColor.textSecondary).accessibilityLabel("Se repite") }
                        if tarea.scope == .personal { Image(systemName: "lock.fill").font(.system(size: 12)).foregroundStyle(JadeColor.textSecondary).accessibilityLabel("Personal") }
                    }
                    if let detalle { Text(verbatim: detalle).font(.jade(.footnote)).foregroundStyle(atrasada ? JadeColor.danger : JadeColor.textSecondary) }
                }
                Spacer(minLength: 0)
                if tarea.pendingSync { PendingSyncIcon() }
                QuienView(id: tarea.assignment == .shared ? nil : tarea.assigneeId)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, JadeSpacing.xs).frame(minHeight: 60)
        .background(tarea.isDone ? JadeColor.lime : JadeColor.surface, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusCard))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusCard).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
    }

    private var atrasada: Bool { (dias ?? 0) < 0 && !tarea.isDone }

    private var detalle: String? {
        var partes: [String] = []
        if let d = dias {
            partes.append(d < 0 ? String(localized: "Atrasada \(-d) d") : d == 0 ? String(localized: "Hoy") : d == 1 ? String(localized: "Mañana") : tarea.dueDay!.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Locale(identifier: "es_ES"))))
            if let h = tarea.dueTime { partes[partes.count - 1] += " · \(h)" }
        }
        if let estancia { partes.append(estancia.name) }
        if tarea.assignment == .shared { partes.append(String(localized: "De los dos")) }
        if tarea.assignment == .rotating, let n = model.nombre(de: tarea.assigneeId) { partes.append(String(localized: "Turno de \(n)")) }
        if !subtareas.isEmpty { partes.append("\(subtareas.filter(\.isDone).count)/\(subtareas.count)") }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }

    private func completar() {
        let r = model.repoTareas()
        try? tarea.isDone ? r?.reabrir(tarea) : r?.completar(tarea)
        model.actualizarPendientes()
        model.pedirSync()
    }
}
