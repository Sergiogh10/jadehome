import JadeCore
import JadeUI
import SwiftData
import SwiftUI

private extension MapaMundi.Modo {
    var titulo: LocalizedStringKey { switch self { case .juntos: "Juntos"; case .cadaUno: "Cada uno"; case .sonados: "Soñados" } }
}

/// Trazos ya construidos en un lienzo de ancho `MapaMundi.proporcion` y alto 1.
@MainActor private let trazos: [(codigo: String, path: Path)] = MapaMundi.territorios.map { t in
    var p = Path()
    for anillo in t.anillos { p.addLines(anillo.map { CGPoint(x: $0.x, y: $0.y) }); p.closeSubpath() }
    return (t.codigo, p)
}

private struct Elegido: Identifiable { let id: String }

/// Mapa del mundo (lienzo `TravelMapDesktop`, adaptado al iPhone): tocar un país abre su ficha.
struct MapaView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<CountryVisit> { $0.deletedAt == nil }) private var visitas: [CountryVisit]
    @Query(filter: #Predicate<DreamDestination> { $0.deletedAt == nil }) private var destinos: [DreamDestination]
    @Query(filter: #Predicate<Trip> { $0.deletedAt == nil }) private var viajes: [Trip]

    @State private var modo: MapaMundi.Modo = .juntos
    @State private var zoom: CGFloat = 1
    @State private var zoomAlEmpezar: CGFloat?
    @State private var centro = CGPoint(x: MapaMundi.proporcion / 2, y: 0.5)
    @State private var centroAlEmpezar: CGPoint?
    @State private var elegido: Elegido?

    private var estados: [String: MapaMundi.Estado] {
        MapaMundi.estados(modo: modo, visitados: Pasaporte.visitados(visitas), sonados: destinos.map(\.countryCode),
                          proximos: Viajes.proximo(viajes)?.countries ?? [], yo: model.yoId ?? UUID())
    }
    private var pareja: String { model.integrantes.first { $0.id.lowercased() != model.yoId?.uuidString.lowercased() }?.nombre ?? String(localized: "La otra persona") }

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            CabeceraModulo(titulo: "Nuestro mundo", ambito: .family)
            FlowLayout(spacing: JadeSpacing.xs) { ForEach(MapaMundi.Modo.allCases, id: \.self) { m in Chip(m.titulo, activo: modo == m) { modo = m } } }
            lienzo
            leyenda
            HStack(spacing: JadeSpacing.xs) {
                Chip("Acercar", activo: false) { ampliar(zoom * 1.8) }
                Chip("Alejar", activo: false) { ampliar(zoom / 1.8) }
                Chip("Todo", activo: false) { zoom = 1; centro = CGPoint(x: MapaMundi.proporcion / 2, y: 0.5) }
            }
            lista
        }
        .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $elegido) { e in PaisSheet(codigo: e.id) }
    }

    // MARK: Lienzo

    /// De coordenadas del mapa a puntos de pantalla. Con zoom 1 se ve el mundo entero.
    private func transformacion(_ tam: CGSize) -> CGAffineTransform {
        let escala = min(tam.width / MapaMundi.proporcion, tam.height) * zoom
        return CGAffineTransform(translationX: tam.width / 2 - centro.x * escala, y: tam.height / 2 - centro.y * escala).scaledBy(x: escala, y: escala)
    }

    private var lienzo: some View {
        GeometryReader { geo in
            let t = transformacion(geo.size)
            let estados = estados
            Canvas { ctx, _ in
                for pais in trazos {
                    let p = pais.path.applying(t)
                    let estado = estados[pais.codigo] ?? .ninguno
                    ctx.fill(p, with: .color(color(estado)))
                    ctx.stroke(p, with: .color(JadeColor.ink), style: StrokeStyle(lineWidth: estado == .sonado ? 1.6 : 0.5, lineJoin: .round, dash: estado == .sonado ? [3, 2] : []))
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { toque in
                let q = toque.location.applying(t.inverted())
                // El último pintado es el más pequeño: manda sobre el que lo rodea.
                if let pais = trazos.last(where: { $0.path.contains(q) }), Paises.buscar(pais.codigo) != nil { elegido = Elegido(id: pais.codigo) }
            })
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { g in
                let origen = centroAlEmpezar ?? centro
                centroAlEmpezar = origen
                centro = dentro(CGPoint(x: origen.x - g.translation.width / t.a, y: origen.y - g.translation.height / t.a))
            }.onEnded { _ in centroAlEmpezar = nil })
            .simultaneousGesture(MagnifyGesture().onChanged { g in
                let origen = zoomAlEmpezar ?? zoom
                zoomAlEmpezar = origen
                ampliar(origen * g.magnification)
            }.onEnded { _ in zoomAlEmpezar = nil })
        }
        .frame(height: 300)
        .background(JadeColor.petrol)
        .clipShape(RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        .accessibilityElement()
        .accessibilityLabel(Text("Mapa del mundo. \(marcados.count) países marcados; están en la lista de debajo."))
    }

    private func ampliar(_ nuevo: CGFloat) { zoom = min(12, max(1, nuevo)) }
    private func dentro(_ p: CGPoint) -> CGPoint { CGPoint(x: min(MapaMundi.proporcion, max(0, p.x)), y: min(1, max(0, p.y))) }

    private func color(_ e: MapaMundi.Estado) -> Color {
        switch e {
        case .juntos: modo == .cadaUno ? JadeColor.jadeDeep : JadeColor.lime
        case .yo: JadeColor.lime
        case .pareja, .sonado: JadeColor.rose
        case .proximo: JadeColor.terracotta
        case .ninguno: JadeColor.cream
        }
    }

    // MARK: Leyenda y lista

    private var leyenda: some View {
        FlowLayout(spacing: JadeSpacing.sm) {
            switch modo {
            case .juntos: muestra(JadeColor.lime, "Juntos"); muestra(JadeColor.terracotta, "Próximo")
            case .cadaUno: muestra(JadeColor.jadeDeep, "Los dos"); muestra(JadeColor.lime, "Yo"); muestra(JadeColor.rose, "\(pareja)")
            case .sonados: muestra(JadeColor.rose, "Soñados"); muestra(JadeColor.terracotta, "Próximo")
            }
        }
    }

    private func muestra(_ color: Color, _ texto: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: 1.5) }.frame(width: 14, height: 14)
            Text(texto).font(.jade(.footnote)).foregroundStyle(JadeColor.text)
        }
    }

    private var marcados: [Pais] { estados.keys.compactMap(Paises.buscar).sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending } }

    /// Lo mismo que el mapa en texto: sirve para VoiceOver y para países diminutos.
    private var lista: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                if marcados.isEmpty { Text("Todavía no hay países en este modo. Tocad uno en el mapa.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary) }
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(marcados, id: \.codigo) { p in Chip("\(p.nombre)", activo: false) { elegido = Elegido(id: p.codigo) } } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
