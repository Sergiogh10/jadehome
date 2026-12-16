import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Despensa: qué hay en casa, dónde, cuánto y cuándo caduca. Siempre familiar.
struct PantryView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<PantryItem> { $0.deletedAt == nil }) private var existencias: [PantryItem]
    @Query(filter: #Predicate<PantryLocation> { $0.deletedAt == nil }, sort: \PantryLocation.position) private var ubicaciones: [PantryLocation]
    @Query(filter: #Predicate<Product> { $0.deletedAt == nil }) private var productos: [Product]
    @State private var filtro: UUID?
    @State private var anadir = false
    @State private var cargado = false

    private var porProducto: [UUID: Product] { Dictionary(productos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
    private var visibles: [PantryItem] {
        existencias.filter { filtro == nil || $0.locationId == filtro }
            .sorted { (porProducto[$0.productId]?.name ?? "") < (porProducto[$1.productId]?.name ?? "") }
    }
    private var agotados: Int { existencias.filter(\.isOut).count }
    private var caducan: [PantryItem] {
        existencias.filter { (PantryRepository.diasHastaCaducar($0) ?? Int.max) <= 7 }
            .sorted { (PantryRepository.diasHastaCaducar($0) ?? 0) < (PantryRepository.diasHastaCaducar($1) ?? 0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Despensa")
                if !cargado {
                    LoadingState(rows: 3)
                } else if existencias.isEmpty {
                    EmptyState(symbol: "cabinet", title: "La despensa está vacía", message: "Se llena sola al terminar una compra, o puedes añadir productos a mano.", actionTitle: "Añadir producto") { anadir = true }
                } else {
                    resumen
                    selector
                    ForEach(visibles) { a in FilaDespensa(articulo: a, producto: porProducto[a.productId], ubicacion: ubicaciones.first { $0.id == a.locationId }) }
                    JadeButton("Añadir producto", variant: .secondary) { anadir = true }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .task {
            try? model.repoDespensa()?.prepararUbicaciones()
            try? await Task.sleep(for: .milliseconds(150))
            cargado = true
        }
        .sheet(isPresented: $anadir) { AnadirADespensaSheet(ubicaciones: ubicaciones) }
    }

    private var resumen: some View {
        HStack(spacing: JadeSpacing.sm) {
            tarjeta(titulo: "Caducan pronto", valor: caducan.count, color: JadeColor.terracotta)
            tarjeta(titulo: "Agotados", valor: agotados, color: JadeColor.sun)
        }
    }

    private func tarjeta(titulo: LocalizedStringKey, valor: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(valor)").font(.jade(.figureL)).foregroundStyle(JadeColor.ink)
            Text(titulo).font(.jade(.label)).foregroundStyle(JadeColor.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(JadeSpacing.sm)
        .background(color, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusCard))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusCard).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        .accessibilityElement(children: .combine)
    }

    private var selector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JadeSpacing.xs) {
                chip("Todo", activo: filtro == nil) { filtro = nil }
                ForEach(ubicaciones) { u in chip(u.name, activo: filtro == u.id) { filtro = u.id } }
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
}

private struct FilaDespensa: View {
    @Environment(AppModel.self) private var model
    let articulo: PantryItem
    let producto: Product?
    let ubicacion: PantryLocation?

    private var dias: Int? { PantryRepository.diasHastaCaducar(articulo) }

    var body: some View {
        JadeCard {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: producto?.name ?? "—").font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                    Spacer()
                    if articulo.pendingSync { PendingSyncIcon() }
                    Text(verbatim: ubicacion?.name ?? "").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                }
                if let dias { Text(textoCaducidad(dias)).font(.jade(.footnote)).foregroundStyle(dias < 0 ? JadeColor.danger : JadeColor.textSecondary) }
                controles
            }
        }
        .contextMenu { Button(role: .destructive) { quitar() } label: { Label("Quitar de la despensa", systemImage: "trash") } }
    }

    private func textoCaducidad(_ d: Int) -> LocalizedStringKey {
        d < 0 ? "Caducó hace \(-d) días" : d == 0 ? "Caduca hoy" : d == 1 ? "Caduca mañana" : "Caduca en \(d) días"
    }

    @ViewBuilder private var controles: some View {
        if let q = articulo.quantity {
            HStack(spacing: JadeSpacing.sm) {
                boton("minus", etiqueta: "Quitar uno") { ajustar(-1) }
                Text(verbatim: "\(q.formatted(.number.locale(Locale(identifier: "es_ES")).precision(.fractionLength(0...3)))) \(articulo.unit ?? "")")
                    .font(.jade(.title3)).foregroundStyle(JadeColor.text).frame(minWidth: 80)
                boton("plus", etiqueta: "Añadir uno") { ajustar(1) }
                Spacer()
                if articulo.isOut { Text("Agotado").font(.jade(.label)).foregroundStyle(JadeColor.danger) }
            }
        } else {
            HStack(spacing: JadeSpacing.xs) {
                nivel("Hay", .available)
                nivel("Poco", .low)
                nivel("Agotado", .out)
            }
        }
    }

    private func nivel(_ t: LocalizedStringKey, _ n: Level) -> some View {
        Button { cambiar(n) } label: {
            Text(t).font(.jade(.label)).foregroundStyle(JadeColor.ink)
                .frame(maxWidth: .infinity, minHeight: JadeMetrics.minTapTarget)
                .background(articulo.level == n ? (n == .out ? JadeColor.sun : JadeColor.lime) : JadeColor.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
        .accessibilityAddTraits(articulo.level == n ? .isSelected : [])
    }

    private func boton(_ simbolo: String, etiqueta: LocalizedStringKey, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: simbolo).font(.system(size: 18, weight: .bold)).foregroundStyle(JadeColor.ink)
                .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                .background(JadeColor.lime, in: Circle()).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
        .accessibilityLabel(etiqueta)
    }

    private func ajustar(_ d: Double) { try? model.repoDespensa()?.ajustar(articulo, delta: d); tras() }
    private func cambiar(_ n: Level) { try? model.repoDespensa()?.cambiarNivel(articulo, a: n); tras() }
    private func quitar() { try? model.repoDespensa()?.quitar(articulo); tras() }
    private func tras() { model.actualizarPendientes(); model.pedirSync() }
}

private struct AnadirADespensaSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let ubicaciones: [PantryLocation]
    @State private var nombre = ""
    @State private var codigo = ""
    @State private var ubicacion: UUID?
    @State private var exacto = false
    @State private var cantidad = 1.0
    @State private var conCaducidad = false
    @State private var caduca = Date.now
    @State private var escanear = false
    @State private var aviso: LocalizedStringKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Añadir a la despensa").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                HStack(spacing: JadeSpacing.xs) {
                    JadeTextField("Producto", text: $nombre, capitalization: .sentences)
                    Button { escanear = true } label: {
                        Image(systemName: "barcode.viewfinder").font(.system(size: 22, weight: .semibold)).foregroundStyle(JadeColor.ink)
                            .frame(width: JadeMetrics.buttonHeight, height: JadeMetrics.buttonHeight)
                            .background(JadeColor.sand, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
                            .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                    }
                    .accessibilityLabel("Escanear código de barras")
                }
                if !codigo.isEmpty { Text("Código: \(codigo)").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary) }
                if let aviso { Text(aviso).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary) }

                Text("Ubicación").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: JadeSpacing.xs) {
                        ForEach(ubicaciones) { u in
                            Button { ubicacion = u.id } label: {
                                Text(verbatim: u.name).font(.jade(.label)).foregroundStyle(JadeColor.ink)
                                    .padding(.horizontal, JadeSpacing.sm).frame(minHeight: JadeMetrics.minTapTarget)
                                    .background((ubicacion ?? ubicaciones.first?.id) == u.id ? JadeColor.lime : JadeColor.surface, in: Capsule())
                                    .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                            }
                        }
                    }
                }
                Toggle("Contar unidades exactas", isOn: $exacto).font(.jade(.body)).tint(JadeColor.jadeDeep)
                if exacto { Stepper("Cantidad: \(cantidad.formatted(.number.locale(Locale(identifier: "es_ES"))))", value: $cantidad, in: 1...999, step: 1).font(.jade(.body)) }
                Toggle("Tiene fecha de caducidad", isOn: $conCaducidad).font(.jade(.body)).tint(JadeColor.jadeDeep)
                if conCaducidad { DatePicker("Caduca el", selection: $caduca, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")) }
                JadeButton("Guardar") { guardar() }.disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .sheet(isPresented: $escanear) { BarcodeScannerView { leido($0) } }
    }

    /// Busca el código en el catálogo propio; si no está, se queda para guardarlo con el producto nuevo.
    private func leido(_ c: String) {
        codigo = c
        if let p = try? model.repoDespensa()?.producto(codigo: c) {
            nombre = p.name
            exacto = p.tracking == .exact
            aviso = "Producto encontrado en vuestro catálogo."
        } else {
            aviso = "Código nuevo: se guardará con este producto."
        }
    }

    private func guardar() {
        guard let compra = model.repoCompra(), let despensa = model.repoDespensa(),
              let destino = ubicaciones.first(where: { $0.id == (ubicacion ?? ubicaciones.first?.id) }) else { return }
        let limpio = nombre.trimmingCharacters(in: .whitespaces)
        let producto = (try? despensa.producto(codigo: codigo)) ?? (try? compra.crearProducto(nombre: limpio, codigo: codigo.isEmpty ? nil : codigo))
        guard let producto else { return }
        if exacto { producto.tracking = .exact }
        _ = try? despensa.guardar(producto: producto, en: destino, cantidad: exacto ? cantidad : nil, caduca: conCaducidad ? caduca : nil)
        model.actualizarPendientes()
        model.pedirSync()
        dismiss()
    }
}
