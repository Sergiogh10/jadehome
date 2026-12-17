import JadeCore
import JadeUI
import SwiftData
import SwiftUI

extension AppModel {
    @MainActor func repoDeseos() -> DeseosRepository? {
        guard let id = yoId else { return nil }
        return DeseosRepository(context: container.mainContext, currentUserId: id)
    }
    func guardadoLocal() { actualizarPendientes(); pedirSync() }
}

private enum FiltroDeseos: CaseIterable {
    case todo, cosas, experiencias, muyDeseado
    var titulo: LocalizedStringKey {
        switch self { case .todo: "Todo"; case .cosas: "Cosas"; case .experiencias: "Experiencias"; case .muyDeseado: "Muy deseado" }
    }
}

extension WishPriority {
    var texto: String {
        switch self {
        case .high: String(localized: "♥♥♥ Muy deseado"); case .medium: String(localized: "♥♥ Me encantaría"); case .low: String(localized: "♥ Capricho")
        }
    }
}

/// Listas de deseos (lienzo `WishMobile`). Las reservas y «Mis regalos pendientes» son solo de quien regala:
/// en este iPhone nunca hay reservas de la otra persona.
struct DeseosView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<Wish> { $0.deletedAt == nil }, sort: \Wish.createdAt, order: .reverse) private var deseos: [Wish]
    @Query(filter: #Predicate<GiftReservation> { $0.deletedAt == nil }) private var reservas: [GiftReservation]
    @Query(filter: #Predicate<WishImage> { $0.deletedAt == nil }) private var fotos: [WishImage]
    @State private var dePareja: Bool
    @State private var filtro: FiltroDeseos = .todo
    @State private var creando = false
    @AppStorage("deseosEnLista") private var enLista = false
    @State private var editando: Wish?
    @State private var viendo: Wish?
    @State private var regalo: GiftReservation?

    init(mios: Bool = false) { _dePareja = State(initialValue: !mios) }

    private var pareja: Miembro? { model.integrantes.first { $0.id.lowercased() != model.yoId?.uuidString.lowercased() } }
    private var viendoPareja: Bool { dePareja && pareja != nil }
    private var lista: [Wish] {
        deseos.filter { (viendoPareja ? $0.ownerId != model.yoId : $0.ownerId == model.yoId) }.filter {
            switch filtro {
            case .todo: true
            case .cosas: $0.type == .product
            case .experiencias: $0.type == .experience
            case .muyDeseado: $0.priority == .high
            }
        }
    }
    private func foto(_ d: Wish) -> UUID? { fotos.first { $0.wishId == d.id }?.attachmentId }
    private var pendientes: [GiftReservation] { Regalos.pendientes(reservas) }
    private func reserva(_ d: Wish) -> GiftReservation? { reservas.first { $0.wishId == d.id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Deseos", ambito: .family)
                if let pareja {
                    HStack(spacing: JadeSpacing.xs) {
                        Chip("De \(pareja.nombre)", activo: dePareja) { dePareja = true }
                        Chip("Los míos", activo: !dePareja) { dePareja = false }
                    }
                }
                if viendoPareja {
                    JadeCard(fill: JadeColor.dataPanel) {
                        Label("Modo sorpresa. Lo que reserves es invisible para la otra persona: sin avisos, sin actividad y su lista sigue igual.", systemImage: "eye.slash")
                            .font(.jade(.footnote)).foregroundStyle(JadeColor.cream).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(FiltroDeseos.allCases, id: \.self) { f in Chip(f.titulo, activo: filtro == f) { filtro = f } } }
                if !lista.isEmpty {
                    Button { enLista.toggle() } label: {
                        Label(enLista ? "Ver en cuadrícula" : "Ver en lista", systemImage: enLista ? "square.grid.2x2" : "list.bullet").font(.jade(.label))
                            .frame(minHeight: JadeMetrics.minTapTarget)
                    }
                    .foregroundStyle(JadeColor.textSecondary).frame(maxWidth: .infinity, alignment: .trailing)
                }
                if lista.isEmpty {
                    EmptyState(symbol: "gift", title: "Nada por aquí", message: viendoPareja ? "Cuando apunte algo, aparecerá aquí." : "Apunta lo que te apetece: cosas o experiencias.", actionTitle: viendoPareja ? nil : "Añadir deseo") { creando = true }
                } else if enLista {
                    ForEach(lista) { d in fila(d) }
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: JadeSpacing.sm), GridItem(.flexible())], spacing: JadeSpacing.sm) {
                        ForEach(lista) { d in tarjeta(d) }
                    }
                }
                if !viendoPareja { JadeButton("Añadir deseo") { creando = true } }
                // Solo junto a la lista de la otra persona: al enseñar la propia no debe asomar ningún regalo.
                if viendoPareja, !pendientes.isEmpty { regalosPendientes }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .sheet(isPresented: $creando) { DeseoSheet() }
        .sheet(item: $editando) { d in DeseoSheet(deseo: d) }
        .sheet(item: $viendo) { d in DeseoDetalle(deseo: d) }
        .sheet(item: $regalo) { r in RegaloSheet(reserva: r, deseo: deseos.first { $0.id == r.wishId }) }
    }

    private func tarjeta(_ d: Wish) -> some View {
        let r = viendoPareja ? reserva(d) : nil
        return Button { if viendoPareja { viendo = d } else { editando = d } } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).fill(d.type == .product ? JadeColor.sand : JadeColor.petrol)
                    if let f = foto(d) { FotoDeseo(id: f) }
                    else { Image(systemName: d.type == .product ? "shippingbox.fill" : "sparkles").font(.system(size: 34, weight: .semibold)).foregroundStyle(JadeColor.ink) }
                }
                .frame(height: 96)
                Text(verbatim: d.priority.texto).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                Text(verbatim: d.name).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).lineLimit(2).multilineTextAlignment(.leading)
                if let p = d.price { Text(verbatim: model.dinero(p)).font(.jade(.title3)).monospacedDigit().foregroundStyle(JadeColor.text) }
                if let host = d.url.flatMap(URL.init(string:))?.host() { Label(host, systemImage: "link").font(.jade(.footnote)).foregroundStyle(JadeColor.jadeDeep).lineLimit(1) }
                if d.obtained { Text("Ya lo tiene").font(.jade(.label)).foregroundStyle(JadeColor.jadeDeep) }
                if let r { Text(r.status == .reserved ? "Reservado · tuyo" : "Comprado · tuyo").font(.jade(.label)).foregroundStyle(JadeColor.ink).padding(.horizontal, 8).padding(.vertical, 3).background(JadeColor.sun, in: Capsule()) }
                Spacer(minLength: 0)
            }
            .padding(JadeSpacing.sm).frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
            .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
            .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func fila(_ d: Wish) -> some View {
        let r = viendoPareja ? reserva(d) : nil
        return JadeCard(action: { if viendoPareja { viendo = d } else { editando = d } }) {
            HStack(spacing: JadeSpacing.sm) {
                if let f = foto(d) { FotoDeseo(id: f).frame(width: 48, height: 48) }
                else { Image(systemName: d.type == .product ? "shippingbox.fill" : "sparkles").font(.system(size: 20, weight: .bold)).foregroundStyle(JadeColor.text) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: d.name).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).lineLimit(2)
                    Text(verbatim: [d.priority.texto, d.obtained ? String(localized: "Ya lo tiene") : nil, r.map { String(localized: "\($0.status.texto) · tuyo") }].compactMap { $0 }.joined(separator: " · "))
                        .font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                }
                Spacer(minLength: 0)
                if let p = d.price { Text(verbatim: model.dinero(p)).font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text) }
            }
        }
    }

    private var regalosPendientes: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack {
                Text("Mis regalos pendientes").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                Spacer()
                ScopeBadge(.personal)
            }
            ForEach(pendientes) { r in
                let d = deseos.first { $0.id == r.wishId }
                JadeCard(fill: JadeColor.rose, action: { regalo = r }) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: d?.name ?? String(localized: "Deseo retirado")).font(.jade(.bodyStrong))
                        Text(verbatim: [r.status.texto, r.occasion.texto, r.deliverOn.map { String(localized: "entrega \(diaCorto($0))") }].compactMap { $0 }.joined(separator: " · ")).font(.jade(.footnote))
                        if let a = Regalos.aviso(d) { Text(a == .yaLoTiene ? "Ojo: dice que ya lo tiene." : "El deseo ya no está en su lista.").font(.jade(.footnote)).fontWeight(.bold) }
                    }
                    .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
