import JadeCore
import JadeUI
import SwiftUI

/// El «+» de Inicio: añadir un producto a la compra o crear una tarea sin salir de donde estás.
struct CrearRapidoSheet: View {
    enum Eleccion { case tarea }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var eleccion: Eleccion?
    @State private var producto = false
    @State private var nombre = ""
    @State private var fallo: String?

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            Text("Crear").font(.jade(.title1)).foregroundStyle(JadeColor.text)
            if producto {
                JadeTextField("¿Qué falta en casa?", text: $nombre, capitalization: .sentences)
                if let fallo { Text(verbatim: fallo).font(.jade(.footnote)).foregroundStyle(JadeColor.danger) }
                JadeButton("Añadir a la compra") { anadir() }.disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty)
                JadeButton("Atrás", variant: .secondary) { producto = false }
            } else {
                opcion("Producto", "Añádelo a la lista de la compra", "cart", JadeColor.sage) { producto = true }
                opcion("Tarea", "Tuya o de la casa, con fecha y repetición", "checklist", JadeColor.petrol) { eleccion = .tarea; dismiss() }
            }
            Spacer()
        }
        .padding(JadeSpacing.screenMargin).background(JadeColor.bg).presentationDetents([.medium])
    }

    private func opcion(_ t: LocalizedStringKey, _ d: LocalizedStringKey, _ simbolo: String, _ color: Color, _ accion: @escaping () -> Void) -> some View {
        JadeCard(fill: color, action: accion) {
            HStack(spacing: JadeSpacing.sm) {
                Image(systemName: simbolo).font(.system(size: 26, weight: .semibold))
                VStack(alignment: .leading, spacing: 2) { Text(t).font(.jade(.title3)); Text(d).font(.jade(.footnote)) }
                Spacer()
            }
            .foregroundStyle(JadeColor.ink)
        }
    }

    /// Va a la primera lista activa; si todavía no hay ninguna, crea «Compra».
    private func anadir() {
        guard let repo = model.repoCompra() else { return }
        do {
            let lista = try repo.listas().first ?? repo.crearLista(nombre: String(localized: "Compra"))
            _ = try repo.anadir(a: lista, nombre: nombre)
            model.actualizarPendientes(); model.pedirSync()
            dismiss()
        } catch {
            fallo = String(localized: "No se ha podido añadir. Inténtalo de nuevo.")
        }
    }
}

/// Mostrar u ocultar bloques de Inicio y cambiarles el orden. Solo afecta a este iPhone.
struct PersonalizarInicioSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var ajustes = model.ajustes
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            Text("Personalizar Inicio").font(.jade(.title1)).foregroundStyle(JadeColor.text).padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.lg)
            Text("Arrastra para reordenar y apaga lo que no quieras ver. Solo cambia en este iPhone.").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary).padding(.horizontal, JadeSpacing.screenMargin)
            List {
                ForEach(ajustes.homeOrder) { b in
                    Toggle(isOn: Binding(get: { !ajustes.homeHidden.contains(b) }, set: { if $0 { ajustes.homeHidden.remove(b) } else { ajustes.homeHidden.insert(b) } })) {
                        Text(b.titulo).font(.jade(.body)).foregroundStyle(JadeColor.text)
                    }
                    .tint(JadeColor.jadeDeep)
                    .listRowBackground(JadeColor.surface)
                }
                .onMove { ajustes.homeOrder.move(fromOffsets: $0, toOffset: $1) }
            }
            .environment(\.editMode, .constant(.active)).scrollContentBackground(.hidden)
            JadeButton("Listo") { dismiss() }.padding(.horizontal, JadeSpacing.screenMargin).padding(.bottom, JadeSpacing.md)
        }
        .background(JadeColor.bg).presentationDetents([.large])
    }
}
