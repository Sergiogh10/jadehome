import Charts
import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Jade: perfil, registro rápido («Ha comido», medicación, arenero, cepillado), comidas de hoy, peso y salud.
/// Lo que registra uno lo ve el otro al momento, así nadie le da de comer dos veces.
struct PetView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<Pet> { $0.deletedAt == nil }, sort: \Pet.createdAt) private var mascotas: [Pet]
    @Query(filter: #Predicate<PetEvent> { $0.deletedAt == nil }, sort: \PetEvent.occurredAt, order: .reverse) private var todos: [PetEvent]
    @State private var cargado = false
    @State private var nueva = false
    @State private var peso = false
    @State private var salud: PetEventType?
    @State private var deshacer: PetEvent?

    private struct Accion: Identifiable {
        let id: String
        let titulo: LocalizedStringKey
        let tipo: PetEventType
        let detalle: String?
        let simbolo: String
        let color: Color
    }

    private let acciones: [Accion] = [
        Accion(id: "comida", titulo: "Ha comido", tipo: .fed, detalle: nil, simbolo: "fork.knife", color: JadeColor.lime),
        Accion(id: "medi", titulo: "Medicación", tipo: .medication, detalle: nil, simbolo: "pills.fill", color: JadeColor.petrol),
        Accion(id: "arena", titulo: "Arenero limpio", tipo: .care, detalle: "Arenero limpio", simbolo: "trash.fill", color: JadeColor.sand),
        Accion(id: "cepillo", titulo: "Cepillado", tipo: .care, detalle: "Cepillado", simbolo: "comb.fill", color: JadeColor.sun),
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: JadeSpacing.md) {
                    CabeceraModulo(titulo: "Jade", ambito: .family)
                    if !cargado {
                        LoadingState(rows: 3)
                    } else if let jade = mascotas.first {
                        contenido(jade)
                    } else {
                        EmptyState(symbol: "pawprint.fill", title: "Aún no hay nadie aquí", message: "Añade a vuestra mascota para anotar comidas, cuidados y peso entre los dos.", actionTitle: "Añadir mascota") { nueva = true }
                    }
                }
                .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 130)
            }
            if let d = deshacer {
                JadeToast("Anotado", undoTitle: "Deshacer") { try? model.repoMascota()?.deshacer(d); deshacer = nil; sincronizar() }
                    .padding(.bottom, 100).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .task { try? await Task.sleep(for: .milliseconds(150)); cargado = true }
        .sheet(isPresented: $nueva) { NuevaMascotaSheet() }
        .sheet(isPresented: $peso) { if let j = mascotas.first { PesoSheet(mascota: j) } }
        .sheet(item: $salud) { t in if let j = mascotas.first { SaludSheet(mascota: j, tipo: t) } }
    }

    private func eventos(_ j: Pet) -> [PetEvent] { todos.filter { $0.petId == j.id } }

    @ViewBuilder private func contenido(_ jade: Pet) -> some View {
        let ev = eventos(jade)
        let pesos = ResumenMascota.pesos(ev)
        perfil(jade, ultimoPeso: pesos.last?.kg)
        Text("Registro rápido").font(.jade(.title2)).foregroundStyle(JadeColor.text)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: JadeSpacing.sm), GridItem(.flexible())], spacing: JadeSpacing.sm) {
            ForEach(acciones) { a in tarjeta(a, jade, ev) }
        }
        Text("Cada registro se ve al momento en el móvil de la otra persona, así nadie le da de comer dos veces.").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
        comidas(ResumenMascota.comidasDeHoy(ev))
        pesoPanel(pesos)
        saludLista(ResumenMascota.proximos(ev))
    }

    private func perfil(_ j: Pet, ultimoPeso: Double?) -> some View {
        JadeCard(fill: JadeColor.rose) {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                Text(verbatim: j.name).font(.jade(.display)).foregroundStyle(JadeColor.ink)
                HStack(spacing: 6) {
                    if let r = j.breed { etiqueta(r) }
                    if let e = j.edad() { etiqueta(e == 1 ? String(localized: "1 año") : String(localized: "\(e) años")) }
                    if let kg = ultimoPeso { etiqueta(kg.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es_ES"))) + " kg") }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func etiqueta(_ t: String) -> some View {
        Text(verbatim: t).font(.jade(.label)).foregroundStyle(JadeColor.ink).padding(.horizontal, 9).padding(.vertical, 3)
            .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(JadeColor.outline, lineWidth: 1.5) }
    }

    private func tarjeta(_ a: Accion, _ j: Pet, _ ev: [PetEvent]) -> some View {
        let ultima = ResumenMascota.ultima(ev, a.tipo, detalle: a.detalle)
        return JadeCard(fill: a.color, action: {
            if let e = try? model.repoMascota()?.registrar(a.tipo, de: j, detalle: a.detalle) {
                withAnimation { deshacer = e }
                sincronizar()
                Task { try? await Task.sleep(for: .seconds(6)); withAnimation { if deshacer?.id == e.id { deshacer = nil } } }
            }
        }) {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                HStack { Image(systemName: a.simbolo).font(.system(size: 22, weight: .semibold)); Spacer(); Text("+").font(.jade(.title2)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.titulo).font(.jade(.title3))
                    Text(verbatim: ultima.map(cuando) ?? String(localized: "Aún sin registrar")).font(.jade(.footnote))
                }
            }
            .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
        }
        .accessibilityLabel(Text(a.titulo))
        .accessibilityHint("Registra ahora")
    }

    private func cuando(_ e: PetEvent) -> String {
        let cal = Calendar.jade
        let hora = hhmm(e.occurredAt)
        let dia: String
        if cal.isDateInToday(e.occurredAt) { dia = hora }
        else if cal.isDateInYesterday(e.occurredAt) { dia = String(localized: "Ayer") + " " + hora }
        else { dia = e.occurredAt.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "es_ES"))) }
        let quien = e.performedBy == model.yoId ? String(localized: "tú") : (model.nombre(de: e.performedBy) ?? "")
        return quien.isEmpty ? dia : "\(dia) · \(quien)"
    }

    private func comidas(_ c: [PetEvent]) -> some View {
        JadeCard {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                Text("Comidas de hoy").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                if c.isEmpty {
                    Text("Todavía no ha comido hoy.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: JadeSpacing.md) {
                            ForEach(c) { e in
                                VStack(spacing: 4) {
                                    Image(systemName: "checkmark").font(.system(size: 18, weight: .heavy)).foregroundStyle(JadeColor.ink)
                                        .frame(width: 48, height: 48).background(JadeColor.lime, in: Circle())
                                        .overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                                    Text(hhmm(e.occurredAt)).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                                    Text(verbatim: e.performedBy == model.yoId ? String(localized: "Tú") : (model.nombre(de: e.performedBy) ?? "")).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func pesoPanel(_ p: [(fecha: Date, kg: Double)]) -> some View {
        JadeCard(fill: JadeColor.dataPanel) {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                HStack {
                    Text("Peso").font(.jade(.title2)).foregroundStyle(JadeColor.cream)
                    Spacer()
                    if let t = ResumenMascota.tendencia(p) {
                        Text(t == .estable ? "Estable" : t == .sube ? "Sube" : "Baja").font(.jade(.label)).foregroundStyle(JadeColor.lime)
                    }
                }
                if let ultimo = p.last {
                    Text(verbatim: ultimo.kg.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es_ES"))) + " kg").font(.jade(.figureL)).foregroundStyle(JadeColor.lime)
                } else {
                    Text("Aún no hay pesadas.").font(.jade(.callout)).foregroundStyle(JadeColor.cream)
                }
                if p.count >= 2 {
                    Chart(p, id: \.fecha) { punto in
                        LineMark(x: .value("Fecha", punto.fecha), y: .value("kg", punto.kg)).foregroundStyle(JadeColor.lime).interpolationMethod(.catmullRom)
                        PointMark(x: .value("Fecha", punto.fecha), y: .value("kg", punto.kg)).foregroundStyle(JadeColor.lime)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).locale(Locale(identifier: "es_ES"))).foregroundStyle(JadeColor.cream) } }
                    .chartYAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(JadeColor.cream) } }
                    .frame(height: 110)
                    .accessibilityLabel("Gráfico del peso")
                    .accessibilityValue(Text(p.map { String($0.kg) }.joined(separator: ", ")))
                }
                JadeButton("Anotar peso", variant: .secondary) { peso = true }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func saludLista(_ proximos: [PetEvent]) -> some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("Salud y cuidados").font(.jade(.title2)).foregroundStyle(JadeColor.text)
            if proximos.isEmpty {
                Text("No hay avisos pendientes. Anota una vacuna o una desparasitación con su próxima fecha y aparecerá aquí.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
            }
            ForEach(proximos) { e in
                JadeCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: nombreTipo(e)).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                            Text(verbatim: String(localized: "Última: ") + e.occurredAt.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "es_ES")))).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                        }
                        Spacer()
                        if let d = DiaCalendario.fecha(e.nextDueOn) {
                            Text(d.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "es_ES")))).font(.jade(.label)).foregroundStyle(d < .now ? JadeColor.danger : JadeColor.text)
                        }
                    }
                }
            }
            HStack(spacing: JadeSpacing.xs) {
                JadeButton("Vacuna", variant: .secondary) { salud = .vaccine }
                JadeButton("Desparasitar", variant: .secondary) { salud = .deworming }
                JadeButton("Veterinario", variant: .secondary) { salud = .vet_visit }
            }
        }
    }

    private func nombreTipo(_ e: PetEvent) -> String {
        if let d = e.details, !d.isEmpty { return d }
        switch e.type {
        case .vaccine: return String(localized: "Vacuna")
        case .deworming: return String(localized: "Desparasitación")
        case .vet_visit: return String(localized: "Visita al veterinario")
        case .medication: return String(localized: "Medicación")
        default: return String(localized: "Cuidado")
        }
    }

    /// 24 h con dos dígitos (07:47), como pide el formato regional.
    private func hhmm(_ d: Date) -> String { d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "es_ES"))) }

    private func sincronizar() { model.actualizarPendientes(); model.pedirSync() }
}

private struct NuevaMascotaSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var nombre = ""
    @State private var raza = ""
    @State private var conNacimiento = false
    @State private var nacimiento = Date.now

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            Text("Añadir mascota").font(.jade(.title1)).foregroundStyle(JadeColor.text)
            JadeTextField("Nombre", text: $nombre, capitalization: .words)
            JadeTextField("Raza (opcional)", text: $raza, capitalization: .words)
            Toggle("Sé cuándo nació", isOn: $conNacimiento).font(.jade(.body)).tint(JadeColor.jadeDeep)
            if conNacimiento { DatePicker("Nacimiento", selection: $nacimiento, in: ...Date.now, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")) }
            Spacer()
            JadeButton("Guardar") {
                _ = try? model.repoMascota()?.crearMascota(nombre: nombre, nacimiento: conNacimiento ? nacimiento : nil, raza: raza)
                model.actualizarPendientes(); model.pedirSync(); dismiss()
            }
            .disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(JadeSpacing.screenMargin).background(JadeColor.bg).presentationDetents([.medium])
    }
}

private struct PesoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let mascota: Pet
    @State private var texto = ""

    private var kg: Double? {
        Double(texto.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 0 && $0 < 100 ? $0 : nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            Text("Anotar peso").font(.jade(.title1)).foregroundStyle(JadeColor.text)
            JadeTextField("Peso en kg (por ejemplo, 4,2)", text: $texto, keyboard: .decimalPad)
            Spacer()
            JadeButton("Guardar") {
                if let kg { _ = try? model.repoMascota()?.registrar(.weight, de: mascota, kg: kg) }
                model.actualizarPendientes(); model.pedirSync(); dismiss()
            }
            .disabled(kg == nil)
        }
        .padding(JadeSpacing.screenMargin).background(JadeColor.bg).presentationDetents([.medium])
    }
}

extension PetEventType: @retroactive Identifiable { public var id: String { rawValue } }

private struct SaludSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let mascota: Pet
    let tipo: PetEventType
    @State private var nombre = ""
    @State private var conProxima = true
    @State private var proxima = Calendar.jade.date(byAdding: .year, value: 1, to: .now) ?? .now

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            Text(titulo).font(.jade(.title1)).foregroundStyle(JadeColor.text)
            JadeTextField("Nombre (opcional)", text: $nombre, capitalization: .sentences)
            Toggle("Avisar de la próxima", isOn: $conProxima).font(.jade(.body)).tint(JadeColor.jadeDeep)
            if conProxima { DatePicker("Próxima", selection: $proxima, in: Date.now..., displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")) }
            Spacer()
            JadeButton("Guardar") {
                _ = try? model.repoMascota()?.registrar(tipo, de: mascota, detalle: nombre.trimmingCharacters(in: .whitespaces), proxima: conProxima ? proxima : nil)
                model.actualizarPendientes(); model.pedirSync(); dismiss()
            }
        }
        .padding(JadeSpacing.screenMargin).background(JadeColor.bg).presentationDetents([.medium])
    }

    private var titulo: LocalizedStringKey {
        switch tipo { case .vaccine: "Anotar vacuna"; case .deworming: "Anotar desparasitación"; default: "Anotar visita al veterinario" }
    }
}
