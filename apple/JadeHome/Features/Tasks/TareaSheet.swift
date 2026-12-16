import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Crear o editar una tarea: ámbito, responsable o turnos alternos, fecha, repetición, estancia y subtareas.
struct TareaSheet: View {
    private enum Repeticion: String, CaseIterable, Identifiable {
        case no, dia, semana, mes, anio
        var id: String { rawValue }
        var titulo: LocalizedStringKey {
            switch self { case .no: "No se repite"; case .dia: "Cada día"; case .semana: "Cada semana"; case .mes: "Cada mes"; case .anio: "Cada año" }
        }
        var recurrencia: Recurrencia? {
            switch self {
            case .no: nil
            case .dia: Recurrencia(frecuencia: .daily)
            case .semana: Recurrencia(frecuencia: .weekly)
            case .mes: Recurrencia(frecuencia: .monthly)
            case .anio: Recurrencia(frecuencia: .yearly)
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let tarea: HomeTask?
    let estancias: [Room]

    @State private var titulo = ""
    @State private var ambito: JadeScope = .family
    @State private var asignacion: Assignment = .unassigned
    @State private var responsable: UUID?
    @State private var conFecha = false
    @State private var vence = Date.now
    @State private var repeticion: Repeticion = .no
    @State private var prioridad: Priority = .none
    @State private var estancia: UUID?
    @State private var estanciaNueva = ""
    @State private var notas = ""
    @State private var subtareas: [HomeTask] = []
    @State private var subtareaNueva = ""

    private var scopeKind: ScopeKind { ambito == .personal ? .personal : .family }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(tarea == nil ? "Nueva tarea" : "Editar tarea").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                JadeTextField("¿Qué hay que hacer?", text: $titulo, capitalization: .sentences)
                if tarea?.parentId == nil {
                    if tarea == nil || tarea?.ownerId == model.yoId { ScopeToggle(scope: $ambito) }
                    if ambito == .family { asignar }
                    fecha
                    estanciaPicker
                }
                prioridadPicker
                JadeTextField("Notas (opcional)", text: $notas, capitalization: .sentences)
                if let tarea, tarea.parentId == nil { subtareasSeccion(tarea) }
                JadeButton("Guardar") { guardar() }.disabled(titulo.trimmingCharacters(in: .whitespaces).isEmpty || !asignacionValida)
                if let tarea { JadeButton("Borrar tarea", variant: .secondary) { borrar(tarea) } }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear(perform: cargar)
    }

    private var asignacionValida: Bool { asignacion != .assigned || responsable != nil }

    private var asignar: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("Quién la hace").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JadeSpacing.xs) {
                    chip("Sin asignar", activo: asignacion == .unassigned) { asignacion = .unassigned; responsable = nil }
                    ForEach(model.integrantes) { m in
                        chip(m.nombre, activo: asignacion == .assigned && responsable?.uuidString.lowercased() == m.id.lowercased()) { asignacion = .assigned; responsable = UUID(uuidString: m.id) }
                    }
                    chip("De los dos", activo: asignacion == .shared) { asignacion = .shared; responsable = nil }
                    if model.integrantes.count >= 2 { chip("Turnos alternos", activo: asignacion == .rotating) { asignacion = .rotating; responsable = nil } }
                }
            }
        }
    }

    private var fecha: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Toggle("Tiene fecha", isOn: $conFecha).font(.jade(.body)).tint(JadeColor.jadeDeep)
            if conFecha {
                DatePicker("Vence", selection: $vence, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES"))
                Picker("Repetir", selection: $repeticion) { ForEach(Repeticion.allCases) { Text($0.titulo).tag($0) } }.pickerStyle(.menu).tint(JadeColor.text)
            }
        }
    }

    private var estanciaPicker: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("Estancia").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JadeSpacing.xs) {
                    chip("Ninguna", activo: estancia == nil) { estancia = nil }
                    ForEach(estancias) { r in chip(r.name, activo: estancia == r.id) { estancia = r.id } }
                }
            }
            JadeTextField("O crea una estancia nueva", text: $estanciaNueva, capitalization: .words)
        }
    }

    private var prioridadPicker: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("Prioridad").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
            HStack(spacing: JadeSpacing.xs) {
                chip("Normal", activo: prioridad == .none) { prioridad = .none }
                chip("Baja", activo: prioridad == .low) { prioridad = .low }
                chip("Media", activo: prioridad == .medium) { prioridad = .medium }
                chip("Alta", activo: prioridad == .high) { prioridad = .high }
            }
        }
    }

    private func subtareasSeccion(_ t: HomeTask) -> some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("Subtareas").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
            ForEach(subtareas) { s in
                HStack {
                    Button { try? model.repoTareas()?.completar(s); refrescarSub(t); tras() } label: {
                        Image(systemName: s.isDone ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(JadeColor.text)
                            .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                    }
                    .accessibilityLabel(s.isDone ? "Subtarea hecha" : "Completar subtarea")
                    Text(verbatim: s.title).font(.jade(.body)).strikethrough(s.isDone).foregroundStyle(JadeColor.text)
                    Spacer()
                    Button { try? model.repoTareas()?.borrar(tarea: s); refrescarSub(t); tras() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(JadeColor.textSecondary)
                            .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                    }
                    .accessibilityLabel("Quitar subtarea")
                }
            }
            HStack(spacing: JadeSpacing.xs) {
                JadeTextField("Añadir subtarea", text: $subtareaNueva, capitalization: .sentences)
                Button {
                    let n = subtareaNueva.trimmingCharacters(in: .whitespaces)
                    guard !n.isEmpty else { return }
                    _ = try? model.repoTareas()?.crear(DatosTarea(titulo: n, ambito: t.scope), padre: t)
                    subtareaNueva = ""; refrescarSub(t); tras()
                } label: {
                    Image(systemName: "plus").font(.system(size: 18, weight: .bold)).foregroundStyle(JadeColor.ink)
                        .frame(width: JadeMetrics.buttonHeight, height: JadeMetrics.buttonHeight)
                        .background(JadeColor.lime, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
                        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                }
                .accessibilityLabel("Añadir subtarea")
            }
        }
    }

    private func chip(_ t: String, activo: Bool, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Text(verbatim: t).font(.jade(.label)).foregroundStyle(JadeColor.ink)
                .padding(.horizontal, JadeSpacing.sm).frame(minHeight: JadeMetrics.minTapTarget)
                .background(activo ? JadeColor.lime : JadeColor.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
        .accessibilityAddTraits(activo ? .isSelected : [])
    }

    private func chip(_ t: LocalizedStringKey, activo: Bool, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Text(t).font(.jade(.label)).foregroundStyle(JadeColor.ink)
                .padding(.horizontal, JadeSpacing.sm).frame(minHeight: JadeMetrics.minTapTarget)
                .background(activo ? JadeColor.lime : JadeColor.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
        .accessibilityAddTraits(activo ? .isSelected : [])
    }

    private func cargar() {
        guard let t = tarea else { return }
        titulo = t.title; ambito = t.scope == .personal ? .personal : .family; asignacion = t.assignment; responsable = t.assigneeId
        if let d = t.dueDay { conFecha = true; vence = d }
        repeticion = Repeticion.allCases.first { $0.recurrencia?.rrule == t.rrule && t.rrule != nil } ?? .no
        prioridad = t.priority; estancia = t.roomId; notas = t.notes ?? ""
        refrescarSub(t)
    }

    private func refrescarSub(_ t: HomeTask) { subtareas = (try? model.repoTareas()?.subtareas(de: t)) ?? [] }
    private func tras() { model.actualizarPendientes(); model.pedirSync() }

    private func guardar() {
        guard let repo = model.repoTareas() else { return }
        var d = DatosTarea(titulo: titulo, ambito: scopeKind)
        d.notas = notas
        d.asignacion = asignacion
        d.responsable = responsable
        if asignacion == .rotating { d.turnos = model.integrantes.compactMap { UUID(uuidString: $0.id) }.prefix(2).map { $0 } }
        d.prioridad = prioridad
        d.vence = conFecha ? Calendar.jade.startOfDay(for: vence) : nil
        d.recurrencia = repeticion.recurrencia
        let nueva = estanciaNueva.trimmingCharacters(in: .whitespaces)
        d.estancia = nueva.isEmpty ? estancia : (try? repo.crearEstancia(nombre: nueva))?.id
        if let tarea {
            if tarea.parentId != nil { d.ambito = tarea.scope; d.vence = tarea.dueDay; d.estancia = tarea.roomId; d.asignacion = tarea.assignment; d.responsable = tarea.assigneeId }
            try? repo.editar(tarea, con: d)
        } else {
            _ = try? repo.crear(d)
        }
        tras()
        dismiss()
    }

    private func borrar(_ t: HomeTask) { try? model.repoTareas()?.borrar(tarea: t); tras(); dismiss() }
}
