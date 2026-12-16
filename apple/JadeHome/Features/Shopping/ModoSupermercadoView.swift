import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Modo supermercado a una mano (lienzo «ShopMobile»): botones grandes, un toque para coger, progreso arriba.
struct ModoSupermercadoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let lista: ShoppingList
    let tienda: Store?
    @Query private var articulos: [ShoppingItem]
    @State private var terminando = false
    @State private var fallo: AppError?

    init(lista: ShoppingList, tienda: Store?) {
        self.lista = lista
        self.tienda = tienda
        let id = lista.id
        _articulos = Query(filter: #Predicate<ShoppingItem> { $0.listId == id && $0.deletedAt == nil }, sort: \ShoppingItem.position)
    }

    private var cogidos: Int { articulos.filter(\.isChecked).count }
    private var estimado: Int64 { articulos.reduce(0) { $0 + ($1.priceCents ?? 0) * Int64(max(1, ($1.quantity ?? 1).rounded(.up))) } }

    var body: some View {
        VStack(spacing: 0) {
            cabecera
            ScrollView {
                VStack(alignment: .leading, spacing: JadeSpacing.md) {
                    ForEach(Array(agrupar(articulos, orden: tienda?.categoryOrder ?? []).enumerated()), id: \.element.id) { i, g in
                        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                            HStack(spacing: JadeSpacing.xs) {
                                Text(verbatim: "P\(i + 1)").font(.system(size: 12, weight: .heavy)).foregroundStyle(JadeColor.lime)
                                    .padding(.horizontal, 9).padding(.vertical, 3).background(JadeColor.dataPanel, in: RoundedRectangle(cornerRadius: 10))
                                Text(verbatim: g.nombre.uppercased()).font(.jade(.label)).foregroundStyle(JadeColor.ink)
                            }
                            ForEach(g.articulos) { a in fila(a) }
                        }
                    }
                }
                .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, 4).padding(.bottom, JadeSpacing.md)
            }
            pie
        }
        .background(JadeColor.sage.ignoresSafeArea())
    }

    private var cabecera: some View {
        VStack(spacing: JadeSpacing.sm) {
            HStack(spacing: JadeSpacing.sm) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .heavy)).foregroundStyle(JadeColor.ink)
                        .frame(width: 44, height: 44).background(JadeColor.surface, in: Circle()).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: 2) }
                }
                .accessibilityLabel("Salir del modo supermercado")
                VStack(alignment: .leading, spacing: 0) {
                    Text("MODO SUPERMERCADO").font(.system(size: 12, weight: .heavy)).foregroundStyle(JadeColor.ink)
                    Text(verbatim: tienda?.name ?? lista.name).font(.custom(JadeFontFamily.bricolage, size: 30, relativeTo: .title).weight(.heavy)).foregroundStyle(JadeColor.ink).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(verbatim: "\(cogidos)/\(articulos.count)").font(.custom(JadeFontFamily.bricolage, size: 30, relativeTo: .title).weight(.heavy).monospacedDigit()).foregroundStyle(JadeColor.ink)
                    Text("en el carro").font(.system(size: 12, weight: .bold)).foregroundStyle(JadeColor.ink)
                }
            }
            ProgressView(value: Double(cogidos), total: Double(max(articulos.count, 1)))
                .tint(JadeColor.ink).scaleEffect(x: 1, y: 3).padding(.vertical, 4)
                .accessibilityLabel("Productos cogidos")
        }
        .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.sm).padding(.bottom, 14)
    }

    private func fila(_ a: ShoppingItem) -> some View {
        Button {
            try? model.repoCompra()?.alternar(a)
            model.actualizarPendientes()
            model.pedirSync()
        } label: {
            HStack(spacing: JadeSpacing.sm) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: a.name).font(.system(size: 17, weight: .bold)).strikethrough(a.isChecked).foregroundStyle(JadeColor.ink)
                    let meta = [cantidadTexto(a), a.notes].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                    if !meta.isEmpty { Text(verbatim: meta).font(.system(size: 13, weight: .medium)).foregroundStyle(JadeColor.ink) }
                }
                .opacity(a.isChecked ? 0.7 : 1)
                Spacer()
                QuienView(id: a.ownerId)
                Image(systemName: "checkmark").font(.system(size: 22, weight: .heavy)).foregroundStyle(a.isChecked ? JadeColor.lime : JadeColor.textSecondary.opacity(0.4))
                    .frame(width: 46, height: 46).background(a.isChecked ? JadeColor.ink : JadeColor.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(JadeColor.outline, lineWidth: 2) }
            }
            .padding(.leading, JadeSpacing.md).padding(.trailing, 8).frame(minHeight: 64)
            .background(a.isChecked ? JadeColor.lime : JadeColor.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(JadeColor.outline, lineWidth: 2) }
            .offset(y: a.isChecked ? 3 : 0)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(a.isChecked ? .isSelected : [])
    }

    private func terminar() {
        guard cogidos > 0 else { dismiss(); return }
        terminando = true
        fallo = nil
        Task {
            do {
                _ = try await model.terminarCompra(lista: lista, tienda: tienda)
                dismiss()
            } catch let e as AppError { fallo = e } catch { fallo = .server }
            terminando = false
        }
    }

    private var pie: some View {
        VStack(spacing: 10) {
            HStack {
                if estimado > 0 { Text("Estimado: \(Money(cents: estimado).formatted())").font(.jade(.footnote)).foregroundStyle(JadeColor.text) }
                Spacer()
            }
            if let fallo { Text(fallo.message).font(.jade(.footnote)).foregroundStyle(JadeColor.danger) }
            JadeButton(terminando ? "Guardando…" : (cogidos == 0 ? "Salir" : "Terminar compra · \(cogidos) a la despensa")) { terminar() }
                .disabled(terminando)
        }
        .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, 14).padding(.bottom, JadeSpacing.sm)
        .background(JadeColor.surface)
        .overlay(alignment: .top) { Rectangle().fill(JadeColor.outline).frame(height: 2) }
    }
}
