import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Lista de la compra: varias listas, categorías, productos habituales e historial. Siempre familiar.
struct ShoppingView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<ShoppingList> { $0.deletedAt == nil && $0.statusRaw == "active" }, sort: \ShoppingList.createdAt) private var listas: [ShoppingList]
    @Query(filter: #Predicate<Store> { $0.deletedAt == nil }, sort: \Store.name) private var tiendas: [Store]
    @State private var seleccion: UUID?
    @State private var nuevaLista = false
    @State private var cargado = false

    private var actual: ShoppingList? { listas.first { $0.id == seleccion } ?? listas.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                HStack {
                    Text("Compra").font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                    Spacer()
                    ScopeBadge(.family)
                }
                if !cargado {
                    LoadingState(rows: 3)
                } else if listas.isEmpty {
                    EmptyState(symbol: "cart", title: "Todavía no hay listas", message: "Crea la primera lista de la compra; la veréis los dos.", actionTitle: "Crear lista") { nuevaLista = true }
                } else if let lista = actual {
                    selector
                    ListaContenido(lista: lista, tienda: tiendas.first { $0.id == lista.storeId })
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin)
            .padding(.top, JadeSpacing.xl)
            .padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .task { try? await Task.sleep(for: .milliseconds(150)); cargado = true }
        .sheet(isPresented: $nuevaLista) { NuevaListaSheet(tiendas: tiendas) { seleccion = $0 } }
    }

    private var selector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JadeSpacing.xs) {
                ForEach(listas) { l in
                    Button { seleccion = l.id } label: {
                        Text(verbatim: l.name).font(.jade(.label)).foregroundStyle(JadeColor.ink)
                            .padding(.horizontal, JadeSpacing.sm).frame(minHeight: JadeMetrics.minTapTarget)
                            .background(l.id == actual?.id ? JadeColor.lime : JadeColor.surface, in: Capsule())
                            .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                    }
                    .accessibilityAddTraits(l.id == actual?.id ? .isSelected : [])
                }
                Button { nuevaLista = true } label: {
                    Image(systemName: "plus").font(.system(size: 16, weight: .bold)).foregroundStyle(JadeColor.ink)
                        .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                        .background(JadeColor.surface, in: Circle()).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                }
                .accessibilityLabel("Nueva lista")
            }
        }
    }
}

/// Contenido de una lista: añadir, habituales, artículos por categoría, modo supermercado.
private struct ListaContenido: View {
    @Environment(AppModel.self) private var model
    let lista: ShoppingList
    let tienda: Store?
    @Query private var articulos: [ShoppingItem]
    @State private var texto = ""
    @State private var modoSuper = false
    @State private var errorLocal = false
    @State private var habituales: [ProductoHabitual] = []

    init(lista: ShoppingList, tienda: Store?) {
        self.lista = lista
        self.tienda = tienda
        let id = lista.id
        _articulos = Query(filter: #Predicate<ShoppingItem> { $0.listId == id && $0.deletedAt == nil }, sort: \ShoppingItem.position)
    }

    private var grupos: [GrupoCompra] { agrupar(articulos, orden: tienda?.categoryOrder ?? []) }
    private var cogidos: Int { articulos.filter(\.isChecked).count }

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            HStack(spacing: JadeSpacing.xs) {
                JadeTextField("Añadir producto", text: $texto, capitalization: .sentences)
                    .onSubmit { anadir(texto) }
                Button { anadir(texto) } label: {
                    Image(systemName: "plus").font(.system(size: 18, weight: .bold)).foregroundStyle(JadeColor.ink)
                        .frame(width: JadeMetrics.buttonHeight, height: JadeMetrics.buttonHeight)
                        .background(JadeColor.lime, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
                        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                }
                .disabled(texto.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel("Añadir")
            }
            if errorLocal { Text("No se ha podido guardar en este iPhone.").font(.jade(.footnote)).foregroundStyle(JadeColor.danger) }

            if !habituales.isEmpty { chipsHabituales }

            if articulos.isEmpty {
                EmptyState(symbol: "cart", title: "La lista está vacía", message: "Añade lo que falte en casa. Lo que compréis a menudo aparecerá aquí como atajo.")
            } else {
                resumen
                ForEach(grupos) { g in
                    VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                        Text(verbatim: g.nombre.uppercased()).font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                        ForEach(g.articulos) { a in FilaArticulo(articulo: a) }
                    }
                }
                if cogidos > 0 {
                    JadeButton("Vaciar lo comprado", variant: .secondary) { vaciar() }
                }
            }
        }
        .fullScreenCover(isPresented: $modoSuper) { ModoSupermercadoView(lista: lista, tienda: tienda) }
        .onAppear(perform: cargarHabituales)
        .onChange(of: articulos.count) { cargarHabituales() }
    }

    private var resumen: some View {
        HStack(spacing: JadeSpacing.sm) {
            Text("\(cogidos) de \(articulos.count) en el carro").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
            Spacer()
            Button { modoSuper = true } label: {
                Label("Modo supermercado", systemImage: "cart.fill").font(.jade(.label)).foregroundStyle(JadeColor.lime)
                    .padding(.horizontal, JadeSpacing.sm).frame(minHeight: JadeMetrics.minTapTarget)
                    .background(JadeColor.dataPanel, in: Capsule())
            }
        }
    }

    private var chipsHabituales: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xxs) {
            Text("Habituales").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JadeSpacing.xs) {
                    ForEach(habituales) { h in
                        Button { anadir(h.nombre, unidad: h.unidad, categoria: h.categoria) } label: {
                            Text(verbatim: "+ \(h.nombre)").font(.jade(.label)).foregroundStyle(JadeColor.ink)
                                .padding(.horizontal, JadeSpacing.sm).frame(minHeight: JadeMetrics.minTapTarget)
                                .background(JadeColor.sand, in: Capsule()).overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                        }
                    }
                }
            }
        }
    }

    private func cargarHabituales() {
        let abiertos = Set(articulos.filter { !$0.isChecked }.map { $0.name.lowercased() })
        habituales = ((try? model.repoCompra()?.habituales()) ?? []).filter { !abiertos.contains($0.nombre.lowercased()) }
    }

    private func anadir(_ nombre: String, unidad: String? = nil, categoria: String? = nil) {
        let limpio = nombre.trimmingCharacters(in: .whitespaces)
        guard !limpio.isEmpty, let repo = model.repoCompra() else { return }
        do {
            try repo.anadir(a: lista, nombre: limpio, unidad: unidad, categoria: categoria)
            texto = ""
            errorLocal = false
            model.actualizarPendientes()
            model.pedirSync()
        } catch { errorLocal = true }
    }

    private func vaciar() {
        do { try model.repoCompra()?.vaciarComprados(de: lista); model.actualizarPendientes(); model.pedirSync() } catch { errorLocal = true }
    }
}

private struct FilaArticulo: View {
    @Environment(AppModel.self) private var model
    let articulo: ShoppingItem

    var body: some View {
        Button(action: alternar) {
            HStack(spacing: JadeSpacing.sm) {
                Image(systemName: articulo.isChecked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 26, weight: .semibold)).foregroundStyle(JadeColor.text)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: articulo.name).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                        .strikethrough(articulo.isChecked)
                    let detalle = [cantidadTexto(articulo), articulo.notes].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                    if !detalle.isEmpty { Text(verbatim: detalle).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary) }
                }
                Spacer()
                if articulo.pendingSync { PendingSyncIcon() }
                QuienView(id: articulo.isChecked ? articulo.checkedBy : articulo.ownerId)
            }
            .padding(.horizontal, JadeSpacing.sm)
            .frame(minHeight: 56)
            .background(articulo.isChecked ? JadeColor.lime : JadeColor.surface, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusCard))
            .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusCard).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            .opacity(articulo.isChecked ? 0.8 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(articulo.isChecked ? .isSelected : [])
        .contextMenu {
            Button(role: .destructive) { borrar() } label: { Label("Quitar de la lista", systemImage: "trash") }
        }
    }

    private func alternar() {
        try? model.repoCompra()?.alternar(articulo)
        model.actualizarPendientes()
        model.pedirSync()
    }

    private func borrar() {
        try? model.repoCompra()?.borrar(articulo: articulo)
        model.actualizarPendientes()
        model.pedirSync()
    }
}

/// Círculo con la inicial de quien añadió (artículo abierto) o compró (artículo cogido).
struct QuienView: View {
    @Environment(AppModel.self) private var model
    let id: UUID?
    var body: some View {
        if let q = model.inicial(de: id) {
            Text(verbatim: q.letra).font(.system(size: 11, weight: .heavy)).foregroundStyle(JadeColor.ink)
                .frame(width: 24, height: 24).background(q.color, in: Circle()).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: 1.5) }
                .accessibilityHidden(true)
        }
    }
}

private struct NuevaListaSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let tiendas: [Store]
    let alCrear: (UUID) -> Void
    @State private var nombre = ""
    @State private var tienda: UUID?
    @State private var tiendaNueva = ""

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            Text("Nueva lista").font(.jade(.title1)).foregroundStyle(JadeColor.text)
            JadeTextField("Nombre (p. ej. Compra de la semana)", text: $nombre, capitalization: .sentences)
            Text("Supermercado").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JadeSpacing.xs) {
                    ForEach(tiendas) { t in chip(t.name, activo: tienda == t.id) { tienda = (tienda == t.id ? nil : t.id) } }
                }
            }
            JadeTextField("O añade un supermercado nuevo", text: $tiendaNueva, capitalization: .words)
            Spacer()
            JadeButton("Crear lista") { crear() }.disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(JadeSpacing.screenMargin)
        .background(JadeColor.bg)
        .presentationDetents([.medium, .large])
    }

    private func chip(_ t: String, activo: Bool, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Text(verbatim: t).font(.jade(.label)).foregroundStyle(JadeColor.ink)
                .padding(.horizontal, JadeSpacing.sm).frame(minHeight: JadeMetrics.minTapTarget)
                .background(activo ? JadeColor.lime : JadeColor.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
    }

    private func crear() {
        guard let repo = model.repoCompra() else { return }
        var elegida = tiendas.first { $0.id == tienda }
        let nueva = tiendaNueva.trimmingCharacters(in: .whitespaces)
        if !nueva.isEmpty { elegida = try? repo.crearTienda(nombre: nueva, color: "#3E8E6B", ordenCategorias: categoriasPorDefecto) }
        if let l = try? repo.crearLista(nombre: nombre, tienda: elegida) {
            alCrear(l.id)
            model.actualizarPendientes()
            model.pedirSync()
            dismiss()
        }
    }
}

/// Orden de pasillos de partida; se puede ajustar por supermercado.
let categoriasPorDefecto = ["Frutas y verduras", "Panadería", "Carne y pescado", "Lácteos", "Despensa", "Bebidas", "Congelados", "Mascota", "Limpieza e higiene"]
