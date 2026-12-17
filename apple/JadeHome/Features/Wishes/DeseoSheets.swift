import JadeCore
import JadeUI
import PhotosUI
import SwiftData
import SwiftUI

extension GiftStatus {
    var texto: String {
        switch self {
        case .reserved: String(localized: "Reservado"); case .bought: String(localized: "Comprado"); case .wrapped: String(localized: "Envuelto"); case .delivered: String(localized: "Entregado")
        }
    }
}
extension GiftOccasion {
    var texto: String {
        switch self {
        case .birthday: String(localized: "Cumpleaños"); case .anniversary: String(localized: "Aniversario"); case .christmas: String(localized: "Navidad")
        case .just_because: String(localized: "Porque sí"); case .other: String(localized: "Otra ocasión")
        }
    }
}

private func paraEditar(_ m: Money) -> String { m.formatted().replacingOccurrences(of: "\u{00a0}€", with: "").replacingOccurrences(of: " €", with: "") }

/// Crear o editar un deseo propio.
struct DeseoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var deseo: Wish?
    @State private var tipo: WishType = .product
    @State private var prioridad: WishPriority = .medium
    @State private var nombre = ""
    @State private var precio = ""
    @State private var enlace = ""
    @State private var detalle = ""
    @State private var yaLoTengo = false
    @State private var aviso: LocalizedStringKey?
    @State private var confirmandoBorrado = false
    @Query(filter: #Predicate<WishImage> { $0.deletedAt == nil }) private var fotos: [WishImage]
    @State private var eleccion: PhotosPickerItem?
    @State private var fotoNueva: Data?
    @State private var quitarFoto = false

    private var fotoActual: UUID? { quitarFoto ? nil : fotos.first { $0.wishId == deseo?.id }?.attachmentId }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(deseo == nil ? "Nuevo deseo" : "Editar deseo").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                HStack(spacing: JadeSpacing.xs) {
                    Chip("Cosa", activo: tipo == .product) { tipo = .product }
                    Chip("Experiencia", activo: tipo == .experience) { tipo = .experience }
                }
                JadeTextField("Qué te apetece", text: $nombre, capitalization: .sentences)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(WishPriority.allCases, id: \.self) { p in Chip(LocalizedStringKey(p.texto), activo: prioridad == p) { prioridad = p } } }
                JadeTextField("Precio aproximado (opcional)", text: $precio, keyboard: .decimalPad)
                JadeTextField("Enlace (opcional)", text: $enlace, keyboard: .URL)
                if let u = try? Regalos.enlace(enlace), let url = URL(string: u) { EnlaceDeseo(url: url) }
                if let d = fotoNueva, let imagen = UIImage(data: d) {
                    Image(uiImage: imagen).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 220).clipShape(RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
                } else if let id = fotoActual {
                    FotoDeseo(id: id).frame(height: 220)
                }
                PhotosPicker(selection: $eleccion, matching: .images) {
                    Label(fotoNueva == nil && fotoActual == nil ? "Añadir foto" : "Cambiar foto", systemImage: "photo").font(.jade(.bodyStrong)).frame(maxWidth: .infinity, minHeight: JadeMetrics.minTapTarget)
                }
                .foregroundStyle(JadeColor.jadeDeep)
                if fotoNueva != nil || fotoActual != nil { JadeButton("Quitar foto", variant: .secondary) { fotoNueva = nil; eleccion = nil; quitarFoto = true } }
                JadeTextField("Talla, color, detalles (opcional)", text: $detalle, capitalization: .sentences)
                if deseo != nil { Toggle("Ya lo tengo", isOn: $yaLoTengo).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text) }
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                if deseo != nil { JadeButton("Borrar deseo", variant: .secondary) { confirmandoBorrado = true } }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onChange(of: eleccion) { _, item in
            guard let item else { return }
            Task {
                if let original = try? await item.loadTransferable(type: Data.self), let lista = Fotografia.preparar(original) { fotoNueva = lista; quitarFoto = false; aviso = nil }
                else { aviso = "No se ha podido abrir esa foto." }
            }
        }
        .confirmationDialog("¿Borrar este deseo?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { if let d = deseo { try? model.repoDeseos()?.eliminar(d); model.guardadoLocal() }; dismiss() }
            Button("Cancelar", role: .cancel) {}
        }
        .onAppear {
            guard let d = deseo else { return }
            tipo = d.type; prioridad = d.priority; nombre = d.name; precio = d.price.map(paraEditar) ?? ""; enlace = d.url ?? ""; detalle = d.details ?? ""; yaLoTengo = d.obtained
        }
    }

    private func guardar() {
        guard !nombre.trimmingCharacters(in: .whitespaces).isEmpty else { aviso = "Escribe qué te apetece."; return }
        var importe: Money?
        if !precio.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let m = Money.parse(precio), m.cents >= 0 else { aviso = "No entiendo ese importe. Escríbelo así: 1.234,50"; return }
            importe = m
        }
        guard let repo = model.repoDeseos() else { return }
        do {
            let url = try Regalos.enlace(enlace)
            let d = try deseo ?? repo.crear(nombre: nombre, tipo: tipo, prioridad: prioridad, precio: importe, enlace: enlace)
            let t = detalle.trimmingCharacters(in: .whitespaces)
            d.name = String(nombre.trimmingCharacters(in: .whitespaces).prefix(120)); d.type = tipo; d.priority = prioridad
            d.approxPriceCents = importe?.cents; d.url = url; d.details = t.isEmpty ? nil : String(t.prefix(1000)); d.obtained = yaLoTengo
            try repo.guardar(d)
            if fotoNueva != nil || quitarFoto { try repo.ponerFoto(fotoNueva, en: d) }
            model.guardadoLocal(); dismiss()
        } catch ErrorDeseos.enlaceNoValido { aviso = "Ese enlace no parece una web." }
        catch { aviso = "No se ha podido guardar." }
    }
}

struct EnlaceDeseo: View {
    let url: URL
    var body: some View {
        Link(destination: url) {
            Label(url.host() ?? url.absoluteString, systemImage: "link").font(.jade(.bodyStrong)).lineLimit(1).frame(minHeight: JadeMetrics.minTapTarget)
        }
        .foregroundStyle(JadeColor.jadeDeep)
    }
}

/// Ficha del deseo de la otra persona, con la reserva secreta.
struct DeseoDetalle: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let deseo: Wish
    @Query(filter: #Predicate<GiftReservation> { $0.deletedAt == nil }) private var reservas: [GiftReservation]
    @State private var ocasion: GiftOccasion = .birthday
    @Query(filter: #Predicate<WishImage> { $0.deletedAt == nil }) private var fotos: [WishImage]

    private var reserva: GiftReservation? { reservas.first { $0.wishId == deseo.id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                if let f = fotos.first(where: { $0.wishId == deseo.id }) { FotoDeseo(id: f.attachmentId).frame(height: 260) }
                Text(verbatim: deseo.name).font(.jade(.title1)).foregroundStyle(JadeColor.text)
                Text(verbatim: [deseo.priority.texto, deseo.price.map { model.dinero($0) }].compactMap { $0 }.joined(separator: " · ")).font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                if let d = deseo.details { Text(verbatim: d).font(.jade(.body)).foregroundStyle(JadeColor.text) }
                if let u = deseo.url.flatMap(URL.init(string:)), ["http", "https"].contains(u.scheme?.lowercased()) {
                    EnlaceDeseo(url: u)
                }
                if reserva != nil {
                    Text("Lo tienes reservado. Los detalles están en «Mis regalos pendientes».").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                } else {
                    Text("Para qué es").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    FlowLayout(spacing: JadeSpacing.xs) { ForEach(GiftOccasion.allCases, id: \.self) { o in Chip(LocalizedStringKey(o.texto), activo: ocasion == o) { ocasion = o } } }
                    JadeButton("Reservar en secreto") { _ = try? model.repoDeseos()?.reservar(deseo, ocasion: ocasion); model.guardadoLocal(); dismiss() }
                }
                JadeButton("Cerrar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
    }
}

/// Seguimiento privado de un regalo.
struct RegaloSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let reserva: GiftReservation
    let deseo: Wish?
    @State private var estado: GiftStatus = .reserved
    @State private var ocasion: GiftOccasion = .other
    @State private var precio = ""
    @State private var notas = ""
    @State private var conFecha = false
    @State private var entrega = Date.now
    @State private var aviso: LocalizedStringKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(verbatim: deseo?.name ?? String(localized: "Deseo retirado")).font(.jade(.title1)).foregroundStyle(JadeColor.text)
                ScopeBadge(.personal)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(GiftStatus.allCases, id: \.self) { e in Chip(LocalizedStringKey(e.texto), activo: estado == e) { estado = e } } }
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(GiftOccasion.allCases, id: \.self) { o in Chip(LocalizedStringKey(o.texto), activo: ocasion == o) { ocasion = o } } }
                JadeTextField("Lo que ha costado (opcional)", text: $precio, keyboard: .decimalPad)
                Toggle("Con fecha de entrega", isOn: $conFecha).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                if conFecha { DatePicker("Entregar el", selection: $entrega, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")).tint(JadeColor.jadeDeep) }
                JadeTextField("Notas (dónde está escondido…)", text: $notas, capitalization: .sentences)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                JadeButton("Quitar la reserva", variant: .secondary) { try? model.repoDeseos()?.cancelar(reserva); model.guardadoLocal(); Task { await model.reprogramarAvisos() }; dismiss() }
                JadeButton("Cerrar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear {
            estado = reserva.status; ocasion = reserva.occasion; notas = reserva.privateNotes ?? ""
            precio = reserva.realPriceCents.map { paraEditar(Money(cents: $0)) } ?? ""
            if let f = DiaCalendario.fecha(reserva.deliverOn) { conFecha = true; entrega = f }
        }
    }

    private func guardar() {
        var importe: Int64?
        if !precio.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let m = Money.parse(precio), m.cents >= 0 else { aviso = "No entiendo ese importe. Escríbelo así: 1.234,50"; return }
            importe = m.cents
        }
        let t = notas.trimmingCharacters(in: .whitespaces)
        reserva.status = estado; reserva.occasion = ocasion; reserva.realPriceCents = importe
        reserva.privateNotes = t.isEmpty ? nil : String(t.prefix(1000)); reserva.deliverOn = conFecha ? DiaCalendario.texto(entrega) : nil
        do { try model.repoDeseos()?.guardar(reserva); model.guardadoLocal()
            Task { if conFecha { await model.pedirPermisoAvisos() } else { await model.reprogramarAvisos() } }
            dismiss()
        } catch { aviso = "No se ha podido guardar." }
    }
}
