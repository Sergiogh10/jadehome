import JadeCore
import JadeUI
import SwiftData
import SwiftUI

extension AppModel {
    @MainActor func repoViajes() -> ViajesRepository? {
        guard let id = yoId else { return nil }
        return ViajesRepository(context: container.mainContext, currentUserId: id)
    }
}

extension TripStatus {
    var texto: String {
        switch self {
        case .idea: String(localized: "Idea"); case .planning: String(localized: "Planificando"); case .booked: String(localized: "Reservado")
        case .ongoing: String(localized: "En marcha"); case .done: String(localized: "Terminado")
        }
    }
}

extension BookingType {
    var texto: String {
        switch self {
        case .flight: String(localized: "Vuelo"); case .hotel: String(localized: "Alojamiento"); case .car: String(localized: "Coche"); case .train: String(localized: "Tren")
        case .ferry: String(localized: "Ferry"); case .activity: String(localized: "Actividad"); case .insurance: String(localized: "Seguro"); case .transfer: String(localized: "Traslado")
        }
    }
    var simbolo: String {
        switch self {
        case .flight: "airplane"; case .hotel: "bed.double.fill"; case .car: "car.fill"; case .train: "tram.fill"
        case .ferry: "ferry.fill"; case .activity: "ticket.fill"; case .insurance: "shield.fill"; case .transfer: "bus.fill"
        }
    }
}

/// Fechas de un viaje: «2–16 abr 2027 · 14 noches».
func fechasViaje(_ v: Trip) -> String {
    guard let salida = DiaCalendario.fecha(v.startDate) else { return String(localized: "Sin fechas") }
    let formato = Date.FormatStyle.dateTime.day().month(.abbreviated).locale(Locale(identifier: "es_ES"))
    guard let vuelta = DiaCalendario.fecha(v.endDate) else { return salida.formatted(formato.year()) }
    let rango = "\(salida.formatted(formato)) – \(vuelta.formatted(formato.year()))"
    return Viajes.noches(v).flatMap { $0 > 0 ? $0 : nil }.map { "\(rango) · \($0 == 1 ? String(localized: "1 noche") : String(localized: "\($0) noches"))" } ?? rango
}

private enum Seccion: CaseIterable {
    case reservas, itinerario, equipaje, gastos
    var titulo: LocalizedStringKey { switch self { case .reservas: "Reservas"; case .itinerario: "Itinerario"; case .equipaje: "Equipaje"; case .gastos: "Gastos" } }
}

/// Ficha de un viaje (lienzo `TripDetailMobile`).
struct ViajeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let viaje: Trip
    @Query(filter: #Predicate<Booking> { $0.deletedAt == nil }) private var todasReservas: [Booking]
    @Query(filter: #Predicate<ItineraryItem> { $0.deletedAt == nil }) private var todasParadas: [ItineraryItem]
    @Query(filter: #Predicate<PackingItem> { $0.deletedAt == nil }, sort: \PackingItem.createdAt) private var todoEquipaje: [PackingItem]
    @Query(filter: #Predicate<TripExperience> { $0.deletedAt == nil }, sort: \TripExperience.createdAt) private var todasExperiencias: [TripExperience]
    @Query(filter: #Predicate<EntityLink> { $0.deletedAt == nil }) private var enlaces: [EntityLink]
    @Query(filter: #Predicate<FinTransaction> { $0.deletedAt == nil && $0.scopeRaw == "family" && $0.typeRaw == "expense" }, sort: \FinTransaction.date, order: .reverse) private var gastosComunes: [FinTransaction]

    @State private var seccion: Seccion = .reservas
    @State private var editando = false
    @State private var reserva: Booking?
    @State private var nuevaReserva = false
    @State private var nuevaParada = false
    @State private var vinculando = false
    @State private var desbloqueo: Desbloqueo?
    @State private var nuevaCosa = ""
    @State private var paraQuien: UUID?
    @State private var nuevaExperiencia = ""

    private var reservas: [Booking] { todasReservas.filter { $0.tripId == viaje.id }.sorted { ($0.startsAt ?? "9999", $0.createdAt) < ($1.startsAt ?? "9999", $1.createdAt) } }
    private var paradas: [ItineraryItem] { todasParadas.filter { $0.tripId == viaje.id }.sorted { ($0.date, $0.time ?? "99", $0.createdAt) < ($1.date, $1.time ?? "99", $1.createdAt) } }
    private var equipaje: [PackingItem] { todoEquipaje.filter { $0.tripId == viaje.id } }
    private var experiencias: [TripExperience] { todasExperiencias.filter { $0.tripId == viaje.id } }
    private var enlazados: [FinTransaction] {
        let ids = Set(enlaces.filter { $0.toId == viaje.id }.map(\.fromId))
        return gastosComunes.filter { ids.contains($0.id) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                if viaje.deletedAt == nil {
                    CabeceraModulo(titulo: "Viaje", ambito: .family)
                    cabecera
                    presupuesto
                    estado
                    FlowLayout(spacing: JadeSpacing.xs) { ForEach(Seccion.allCases, id: \.self) { s in Chip(s.titulo, activo: seccion == s) { seccion = s } } }
                    switch seccion {
                    case .reservas: listaReservas
                    case .itinerario: itinerario
                    case .equipaje: mochilas
                    case .gastos: gastos
                    }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .onChange(of: viaje.deletedAt) { _, borrado in if borrado != nil { dismiss() } }
        .fullScreenCover(item: $desbloqueo) { d in ParcheDesbloqueadoView(desbloqueo: d) }
        .sheet(isPresented: $editando) { ViajeSheet(viaje: viaje) }
        .sheet(isPresented: $nuevaReserva) { ReservaSheet(viaje: viaje, reserva: nil) }
        .sheet(item: $reserva) { r in ReservaSheet(viaje: viaje, reserva: r) }
        .sheet(isPresented: $nuevaParada) { ParadaSheet(viaje: viaje) }
        .sheet(isPresented: $vinculando) { VincularGastoSheet(viaje: viaje, gastos: gastosComunes.filter { g in !enlazados.contains { $0.id == g.id } }) }
    }

    private var cabecera: some View {
        HStack(spacing: JadeSpacing.sm) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: viaje.title).font(.custom(JadeFontFamily.bricolage, size: 40, relativeTo: .largeTitle).weight(.heavy)).minimumScaleFactor(0.6).lineLimit(2)
                Text(verbatim: fechasViaje(viaje)).font(.jade(.callout))
                if viaje.status != .done, let d = Viajes.diasQueFaltan(viaje) {
                    Text(d == 0 ? "¡Es hoy!" : d == 1 ? "Falta 1 día" : "Faltan \(d) días").font(.jade(.title2))
                }
                Button("Editar viaje") { editando = true }.font(.jade(.label)).frame(minHeight: JadeMetrics.minTapTarget)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let codigo = viaje.countries.first {
                PatchView(codigo: codigo, nombre: Paises.buscar(codigo)?.nombre ?? codigo, size: 96, estado: viaje.status == .done ? .desbloqueado : .proximo)
            }
        }
        .foregroundStyle(JadeColor.ink).padding(JadeSpacing.lg)
        .background(JadeColor.terracotta, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
    }

    private var presupuesto: some View {
        let g = Viajes.gasto(de: viaje.id, reservas: reservas, enlaces: enlaces, movimientos: gastosComunes)
        let fraccion = viaje.budget.map { $0.cents > 0 ? min(1, Double(g.total.cents) / Double($0.cents)) : 0 }
        return VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("Gastado").font(.jade(.label)).foregroundStyle(JadeColor.lime)
            Text(verbatim: model.dinero(g.total)).font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).monospacedDigit().foregroundStyle(JadeColor.lime)
            if let b = viaje.budget {
                Text("de \(model.dinero(b))").font(.jade(.footnote)).foregroundStyle(JadeColor.cream)
                ProgressView(value: fraccion ?? 0).tint(g.total > b ? JadeColor.terracotta : JadeColor.petrol)
            }
        }
        .padding(JadeSpacing.lg).frame(maxWidth: .infinity, alignment: .leading)
        .background(JadeColor.dataPanel, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
        .accessibilityElement(children: .combine)
    }

    private var estado: some View {
        FlowLayout(spacing: JadeSpacing.xs) {
            ForEach(TripStatus.allCases, id: \.self) { s in
                Chip(LocalizedStringKey(s.texto), activo: viaje.status == s) {
                    if s == .done { terminar() } else { ejecutar { repo in viaje.status = s; try repo.guardar(viaje) } }
                }
            }
        }
    }

    /// Si el viaje trae un país nuevo, se celebra su parche.
    private func terminar() {
        guard viaje.status != .done else { return }
        let visitados = Set(((try? model.container.mainContext.fetch(FetchDescriptor<CountryVisit>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []).map(\.countryCode))
        let antes = model.logrosConseguidos()
        ejecutar { try $0.terminar(viaje) }
        if viaje.status == .done, let nuevo = viaje.countries.first(where: { !visitados.contains($0) }) {
            desbloqueo = Desbloqueo(codigo: nuevo, logros: Logro.allCases.filter { model.logrosConseguidos().subtracting(antes).contains($0) })
        }
    }

    // MARK: Reservas

    @ViewBuilder private var listaReservas: some View {
        if reservas.isEmpty { EmptyState(symbol: "ticket", title: "Sin reservas", message: "Vuelos, alojamientos y entradas, con su localizador.") }
        ForEach(reservas) { r in
            JadeCard(action: { reserva = r }) {
                HStack(spacing: JadeSpacing.sm) {
                    Image(systemName: r.type.simbolo).font(.system(size: 20, weight: .semibold)).foregroundStyle(JadeColor.ink)
                        .frame(width: 44, height: 44).background(JadeColor.petrol, in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: r.provider).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                        Text(verbatim: detalle(r)).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                        if let l = r.locator { Text(verbatim: l).font(.system(.footnote, design: .monospaced)).foregroundStyle(JadeColor.text) }
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(r.confirmed ? "Confirmada" : "Pendiente").font(.jade(.label)).foregroundStyle(JadeColor.ink)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(r.confirmed ? JadeColor.lime : JadeColor.sun, in: Capsule())
                        if let c = r.costCents { Text(verbatim: model.dinero(Money(cents: c))).font(.jade(.footnote)).monospacedDigit().foregroundStyle(JadeColor.text) }
                    }
                }
            }
        }
        JadeButton("Añadir reserva") { nuevaReserva = true }
    }

    private func detalle(_ r: Booking) -> String {
        let trayecto = [r.fromPlace, r.toPlace].compactMap { $0 }.joined(separator: " → ")
        return [r.type.texto, trayecto.isEmpty ? nil : trayecto, r.startsAt.map { momentoTexto($0) }].compactMap { $0 }.joined(separator: " · ")
    }

    private func momentoTexto(_ s: String) -> String {
        guard let d = DiaCalendario.fecha(String(s.prefix(10))) else { return s }
        return "\(Regional.fechaCorta(d)), \(s.suffix(5))"
    }

    // MARK: Itinerario

    @ViewBuilder private var itinerario: some View {
        if paradas.isEmpty { EmptyState(symbol: "map", title: "Sin paradas", message: "Apuntad qué queréis hacer cada día.") }
        ForEach(Array(Dictionary(grouping: paradas, by: \.date).sorted { $0.key < $1.key }), id: \.key) { dia, lista in
            Text(verbatim: DiaCalendario.fecha(dia).map(Regional.fechaCorta) ?? dia).font(.jade(.title3)).foregroundStyle(JadeColor.text)
            ForEach(lista) { p in
                JadeCard {
                    HStack(spacing: JadeSpacing.sm) {
                        Text(verbatim: p.time ?? "—").font(.jade(.label)).monospacedDigit().foregroundStyle(JadeColor.textSecondary).frame(width: 48, alignment: .leading)
                        VStack(alignment: .leading) {
                            Text(verbatim: p.title).font(.jade(.body)).foregroundStyle(JadeColor.text)
                            if let l = p.locationName { Text(verbatim: l).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary) }
                        }
                        Spacer(minLength: 0)
                        quitar { try $0.quitar(p) }
                    }
                }
            }
        }
        JadeButton("Añadir parada") { nuevaParada = true }

        Text("Que no se nos escape").font(.jade(.title2)).foregroundStyle(JadeColor.text)
        ForEach(experiencias) { x in
            HStack {
                casilla(x.title, marcada: x.done) { try $0.alternar(x) }
                quitar { try $0.quitar(x) }
            }
        }
        HStack(alignment: .bottom, spacing: JadeSpacing.xs) {
            JadeTextField("Experiencia pendiente", text: $nuevaExperiencia, capitalization: .sentences)
            JadeButton("Añadir", variant: .secondary) { ejecutar { try $0.anadirExperiencia(a: viaje.id, titulo: nuevaExperiencia) }; nuevaExperiencia = "" }.fixedSize()
        }
    }

    // MARK: Equipaje

    private var integrantes: [(id: UUID, nombre: String)] { model.integrantes.compactMap { m in UUID(uuidString: m.id).map { ($0, m.nombre) } } }

    @ViewBuilder private var mochilas: some View {
        if equipaje.isEmpty { EmptyState(symbol: "backpack", title: "La maleta está vacía", message: "Apuntad qué hay que meter y quién lo lleva.") }
        else { Text("\(equipaje.filter { $0.packed }.count) de \(equipaje.count)").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary) }
        ForEach(equipaje) { x in
            HStack {
                casilla(x.name, marcada: x.packed) { try $0.alternar(x) }
                Text(verbatim: integrantes.first { $0.id == x.assigneeId }?.nombre ?? String(localized: "Los dos")).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                quitar { try $0.quitar(x) }
            }
        }
        FlowLayout(spacing: JadeSpacing.xs) {
            Chip("Los dos", activo: paraQuien == nil) { paraQuien = nil }
            ForEach(integrantes, id: \.id) { i in Chip("\(i.nombre)", activo: paraQuien == i.id) { paraQuien = i.id } }
        }
        HStack(alignment: .bottom, spacing: JadeSpacing.xs) {
            JadeTextField("Qué llevar", text: $nuevaCosa, capitalization: .sentences)
            JadeButton("Añadir", variant: .secondary) { ejecutar { try $0.anadirEquipaje(a: viaje.id, nombre: nuevaCosa, de: paraQuien) }; nuevaCosa = "" }.fixedSize()
        }
    }

    // MARK: Gastos

    @ViewBuilder private var gastos: some View {
        let g = Viajes.gasto(de: viaje.id, reservas: reservas, enlaces: enlaces, movimientos: gastosComunes)
        JadeCard {
            VStack(spacing: JadeSpacing.xs) {
                linea("Reservas pagadas", g.reservas)
                linea("Gastos comunes del viaje", g.comunes)
            }
        }
        ForEach(enlazados) { m in
            HStack {
                Text(verbatim: m.details ?? String(localized: "Gasto")).font(.jade(.body)).foregroundStyle(JadeColor.text)
                Spacer()
                Text(verbatim: model.dinero(m.amount)).font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text)
                quitar { try $0.desenlazarGasto(m.id, de: viaje.id) }
            }
        }
        JadeButton("Añadir un gasto común", variant: .secondary) { vinculando = true }
        Text("Si una reserva ya está marcada como pagada, no añadáis también su gasto: contaría dos veces.").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
    }

    private func linea(_ titulo: LocalizedStringKey, _ importe: Money) -> some View {
        HStack {
            Text(titulo).font(.jade(.body)).foregroundStyle(JadeColor.text)
            Spacer()
            Text(verbatim: model.dinero(importe)).font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text)
        }
    }

    // MARK: Comunes

    private func casilla(_ texto: String, marcada: Bool, _ accion: @escaping (ViajesRepository) throws -> Void) -> some View {
        Button { ejecutar(accion) } label: {
            HStack(spacing: JadeSpacing.sm) {
                Image(systemName: marcada ? "checkmark.square.fill" : "square").font(.system(size: 24)).foregroundStyle(JadeColor.text)
                Text(verbatim: texto).font(.jade(.body)).strikethrough(marcada).foregroundStyle(JadeColor.text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: JadeMetrics.minTapTarget).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(marcada ? .isSelected : [])
    }

    private func quitar(_ accion: @escaping (ViajesRepository) throws -> Void) -> some View {
        Button { ejecutar(accion) } label: {
            Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(JadeColor.textSecondary)
                .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Quitar"))
    }

    private func ejecutar(_ accion: (ViajesRepository) throws -> Void) {
        guard let repo = model.repoViajes() else { return }
        try? accion(repo)
        model.guardadoLocal()
    }
}
