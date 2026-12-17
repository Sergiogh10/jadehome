import JadeCore
import JadeUI
import SwiftData
import SwiftUI

extension AppModel {
    @MainActor func repoPasaporte() -> PasaporteRepository? {
        guard let id = yoId else { return nil }
        return PasaporteRepository(context: container.mainContext, currentUserId: id)
    }
}

extension Continente {
    var texto: LocalizedStringKey {
        switch self { case .europa: "Europa"; case .america: "América"; case .africa: "África"; case .asia: "Asia"; case .oceania: "Oceanía" }
    }
    var color: Color {
        switch self { case .europa: JadeColor.petrol; case .america: JadeColor.lime; case .africa: JadeColor.terracotta; case .asia: JadeColor.rose; case .oceania: JadeColor.sun }
    }
}

extension Logro {
    var texto: (nombre: LocalizedStringKey, simbolo: String) {
        switch self {
        case .first_country_together: ("Primer país juntos", "heart.fill")
        case .five_countries_together: ("5 países juntos", "star")
        case .ten_countries_together: ("10 países juntos", "star.fill")
        case .three_continents: ("3 continentes", "globe.europe.africa")
        case .five_continents: ("5 continentes", "globe")
        case .aurora: ("Ver auroras", "sparkles")
        case .big_five: ("Los Big Five", "pawprint.fill")
        case .desert_night: ("Dormir en el desierto", "moon.stars.fill")
        case .first_volcano: ("Primer volcán", "mountain.2.fill")
        case .whale_shark: ("Tiburón ballena", "fish.fill")
        case .altitude_4000: ("Más de 4.000 m", "mountain.2")
        case .first_dive: ("Primer buceo", "water.waves")
        }
    }
}

private enum VistaColeccion: CaseIterable {
    case vitrina, mochila, sonados
    var titulo: LocalizedStringKey { switch self { case .vitrina: "Vitrina"; case .mochila: "Mochila"; case .sonados: "Soñados" } }
}

private struct Elegido: Identifiable { let codigo: String; var id: String { codigo } }

/// Pasaporte de aventuras (lienzo `PassportMobile`). Los viajes y el mapa llegan en entregas posteriores.
struct PasaporteView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<CountryVisit> { $0.deletedAt == nil }) private var visitas: [CountryVisit]
    @Query(filter: #Predicate<CountryPatch> { $0.deletedAt == nil }) private var parches: [CountryPatch]
    @Query(filter: #Predicate<AchievementUnlock> { $0.deletedAt == nil }) private var marcados: [AchievementUnlock]
    @Query(filter: #Predicate<DreamDestination> { $0.deletedAt == nil }, sort: \DreamDestination.createdAt) private var destinos: [DreamDestination]
    @Query(filter: #Predicate<DreamPref> { $0.deletedAt == nil }) private var preferencias: [DreamPref]

    @Query(filter: #Predicate<Trip> { $0.deletedAt == nil }, sort: \Trip.createdAt, order: .reverse) private var viajes: [Trip]

    @State private var nuevoViaje = false
    @State private var vista: VistaColeccion = .vitrina
    @State private var buscando = false
    @State private var elegido: Elegido?
    @State private var logro: Logro?
    @State private var cargado = false

    private var visitados: [PaisVisitado] { Pasaporte.visitados(visitas) }
    private var juntos: [PaisVisitado] { visitados.filter(\.juntos) }
    private func cosido(_ codigo: String) -> Bool { parches.contains { $0.countryCode == codigo && $0.physical == .have } }
    private func nombre(_ codigo: String) -> String { Paises.buscar(codigo)?.nombre ?? codigo }
    private var sonados: [DreamDestination] {
        let comunes = Pasaporte.coincidencias(preferencias)
        let ids = Set(visitados.filter(\.juntos).map(\.codigo))
        return destinos.filter { !ids.contains($0.countryCode) }.sorted { (comunes.contains($0.id) ? 0 : 1, $0.createdAt) < (comunes.contains($1.id) ? 0 : 1, $1.createdAt) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                resumen
                if let error = model.ultimoError { ErrorState(message: error.message) { model.pedirSync() } }
                if !cargado && visitas.isEmpty && destinos.isEmpty {
                    LoadingState(rows: 3)
                } else {
                    seccionViajes
                    mapa
                    continentes
                    HStack(spacing: JadeSpacing.xs) { ForEach(VistaColeccion.allCases, id: \.self) { v in Chip(v.titulo, activo: vista == v) { vista = v } } }
                    switch vista {
                    case .vitrina: vitrina
                    case .mochila: mochila
                    case .sonados: listaSonados
                    }
                    JadeButton("Añadir país") { buscando = true }
                    logros
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .task { await model.sincronizar(); cargado = true }
        .sheet(isPresented: $nuevoViaje) { ViajeSheet() }
        .sheet(isPresented: $buscando) { BuscarPaisSheet { codigo in buscando = false; elegido = Elegido(codigo: codigo) } }
        .sheet(item: $elegido) { e in PaisSheet(codigo: e.codigo) }
        .confirmationDialog(logro.map { Text($0.texto.nombre) } ?? Text("Logro"), isPresented: Binding(get: { logro != nil }, set: { if !$0 { logro = nil } }), titleVisibility: .visible, presenting: logro) { l in
            Button(marcados.contains { $0.achievementKey == l.rawValue } ? "Quitar logro" : "Lo hemos conseguido") {
                try? model.repoPasaporte()?.alternar(l); model.guardadoLocal()
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    // MARK: Cabecera

    private var resumen: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack(alignment: .top) {
                Text("Pasaporte de aventuras").font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.cream)
                Spacer(minLength: 0)
                ScopeBadge(.family)
            }
            HStack(alignment: .lastTextBaseline, spacing: JadeSpacing.sm) {
                Text(verbatim: "\(juntos.count)").font(.custom(JadeFontFamily.bricolage, size: 92, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.lime).monospacedDigit()
                Text(juntos.count == 1 ? "país juntos" : "países juntos").font(.jade(.title2)).foregroundStyle(JadeColor.cream)
            }
            HStack(spacing: JadeSpacing.xs) {
                cifra("\(Pasaporte.porContinente(juntos).count)", "continentes")
                cifra("\(visitados.count)", "en total")
                cifra("\(visitados.filter { cosido($0.codigo) }.count)/\(visitados.count)", "parches cosidos")
            }
        }
        .padding(JadeSpacing.lg).frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.lime, style: StrokeStyle(lineWidth: 2, dash: [7, 5])).padding(6) }
        .background(JadeColor.jadeDeep, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
    }

    private func cifra(_ valor: String, _ pie: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: valor).font(.jade(.title2)).monospacedDigit()
            Text(pie).font(.jade(.footnote)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(JadeColor.cream).padding(JadeSpacing.xs).frame(maxWidth: .infinity, alignment: .leading)
        .background(JadeColor.cream.opacity(0.1), in: RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
        .accessibilityElement(children: .combine)
    }

    private var continentes: some View {
        let cuenta = Pasaporte.porContinente(juntos)
        let maximo = max(4, cuenta.values.max() ?? 0)
        return JadeCard {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                Text("Por continente").font(.jade(.title3)).foregroundStyle(JadeColor.text)
                ForEach(Continente.allCases, id: \.self) { c in
                    let n = cuenta[c] ?? 0
                    HStack(spacing: JadeSpacing.xs) {
                        Text(c.texto).font(.jade(.label)).foregroundStyle(JadeColor.text).frame(width: 76, alignment: .leading)
                        HStack(spacing: 3) {
                            ForEach(0..<min(maximo, 8), id: \.self) { i in
                                let lleno = i < Int((Double(n) / Double(maximo) * Double(min(maximo, 8))).rounded(.up))
                                RoundedRectangle(cornerRadius: 6).fill(lleno ? c.color : .clear)
                                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(JadeColor.outline, style: StrokeStyle(lineWidth: 2, dash: lleno ? [] : [4, 3])) }
                                    .frame(height: 20)
                            }
                        }
                        Text(verbatim: "\(n)").font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text).frame(width: 26, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var mapa: some View {
        NavigationLink { MapaView() } label: {
            JadeCard(fill: JadeColor.petrol) {
                HStack {
                    Image(systemName: "map.fill")
                    Text("Nuestro mundo").font(.jade(.title3))
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .foregroundStyle(JadeColor.ink)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: Viajes

    private var seccionViajes: some View {
        let proximo = Viajes.proximo(viajes)
        let orden = viajes.sorted { a, b in
            if (a.status == .done) != (b.status == .done) { return b.status == .done }
            return (a.startDate ?? "9999") < (b.startDate ?? "9999")
        }
        return VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            Text("Viajes").font(.jade(.title2)).foregroundStyle(JadeColor.text)
            if viajes.isEmpty { Text("Todavía no hay ningún viaje apuntado.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary) }
            ForEach(orden) { v in
                NavigationLink { ViajeView(viaje: v) } label: {
                    JadeCard(fill: v.id == proximo?.id ? JadeColor.terracotta : JadeColor.surface) {
                        HStack(spacing: JadeSpacing.sm) {
                            if let codigo = v.countries.first {
                                PatchView(codigo: codigo, nombre: nombre(codigo), size: 56, estado: v.status == .done ? .desbloqueado : .pendiente)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: v.title).font(.jade(.title3))
                                Text(verbatim: "\(v.status.texto) · \(fechasViaje(v))").font(.jade(.footnote))
                                if v.id == proximo?.id, let d = Viajes.diasQueFaltan(v), d > 0 { Text(d == 1 ? "Falta 1 día" : "Faltan \(d) días").font(.jade(.bodyStrong)) }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                        }
                        .foregroundStyle(v.id == proximo?.id ? JadeColor.ink : JadeColor.text)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
            JadeButton("Nuevo viaje", variant: .secondary) { nuevoViaje = true }
        }
    }

    // MARK: Colección

    private let columnas = Array(repeating: GridItem(.flexible(), spacing: JadeSpacing.xs, alignment: .top), count: 3)

    private func celda(_ codigo: String, estado: PatchView.Estado, detalle: String) -> some View {
        Button { elegido = Elegido(codigo: codigo) } label: {
            VStack(spacing: 4) {
                PatchView(codigo: codigo, nombre: nombre(codigo), size: 96, estado: estado, fisico: cosido(codigo))
                Text(verbatim: nombre(codigo)).font(.jade(.label)).foregroundStyle(JadeColor.text).lineLimit(1).minimumScaleFactor(0.7)
                Text(verbatim: detalle).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func detalle(_ v: PaisVisitado) -> String {
        let quien = v.juntos ? nil : v.personas.first.map { $0 == model.yoId ? String(localized: "solo tú") : String(localized: "solo \(model.nombre(de: $0) ?? "—")") }
        return [v.anio, quien ?? (cosido(v.codigo) ? String(localized: "cosido") : String(localized: "falta coser"))].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private var vitrina: some View {
        if visitados.isEmpty && sonados.isEmpty {
            EmptyState(symbol: "globe.europe.africa", title: "El pasaporte está en blanco", message: "Apuntad los países que ya habéis visitado y los que soñáis.")
        } else {
            LazyVGrid(columns: columnas, spacing: JadeSpacing.md) {
                ForEach(visitados) { v in celda(v.codigo, estado: .desbloqueado, detalle: detalle(v)) }
                ForEach(sonados) { d in celda(d.countryCode, estado: .deseado, detalle: String(localized: "soñado")) }
            }
        }
    }

    @ViewBuilder private var mochila: some View {
        let mios = visitados.filter { cosido($0.codigo) }
        if mios.isEmpty {
            EmptyState(symbol: "backpack", title: "La mochila está vacía", message: "Cuando cosáis un parche, marcadlo en la ficha del país.")
        } else {
            LazyVGrid(columns: columnas, spacing: JadeSpacing.md) { ForEach(mios) { v in celda(v.codigo, estado: .desbloqueado, detalle: v.anio ?? "") } }
        }
    }

    @ViewBuilder private var listaSonados: some View {
        if sonados.isEmpty {
            EmptyState(symbol: "heart", title: "Ningún destino soñado", message: "Añadid un país y decid cuánto os apetece.")
        } else {
            let comunes = Pasaporte.coincidencias(preferencias)
            ForEach(sonados) { d in
                JadeCard(action: { elegido = Elegido(codigo: d.countryCode) }) {
                    HStack(spacing: JadeSpacing.sm) {
                        PatchView(codigo: d.countryCode, nombre: nombre(d.countryCode), size: 56, estado: .deseado)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: nombre(d.countryCode)).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                            Text(comunes.contains(d.id) ? "Os apetece a los dos" : "Soñado").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(JadeColor.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: Logros

    private var logros: some View {
        let estados = Pasaporte.logros(visitados, marcados: marcados)
        return VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack {
                Text("Logros").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                Spacer()
                Text("\(estados.filter(\.conseguido).count) de \(estados.count)").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: JadeSpacing.sm) {
                    ForEach(estados) { e in medalla(e) }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func medalla(_ e: EstadoLogro) -> some View {
        Button { if e.logro.esManual { logro = e.logro } } label: {
            VStack(spacing: 6) {
                Image(systemName: e.logro.texto.simbolo).font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(e.conseguido ? JadeColor.ink : JadeColor.textSecondary)
                    .frame(width: 84, height: 84)
                    .background(e.conseguido ? JadeColor.sun : JadeColor.surface, in: Circle())
                    .overlay { Circle().strokeBorder(JadeColor.outline, style: StrokeStyle(lineWidth: 2, dash: e.conseguido ? [] : [5, 4])) }
                Text(e.logro.texto.nombre).font(.jade(.label)).foregroundStyle(JadeColor.text).multilineTextAlignment(.center).lineLimit(2)
                Text(verbatim: pie(e)).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
            }
            .frame(width: 104)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func pie(_ e: EstadoLogro) -> String {
        if let meta = e.logro.meta { return e.conseguido ? String(localized: "conseguido") : "\(e.progreso ?? 0)/\(meta)" }
        return e.fecha.map { String($0.prefix(4)) } ?? String(localized: "pendiente")
    }
}
