import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Pantalla de prueba de la Fase 1: etiquetas personales y familiares que se sincronizan entre los dos iPhone.
struct TagsTestView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<JadeCore.Tag> { $0.deletedAt == nil }, sort: \JadeCore.Tag.name) private var etiquetas: [JadeCore.Tag]
    @State private var nombre = ""
    @State private var ambito: JadeScope = .family
    @State private var errorLocal = false
    @State private var cargado = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Etiquetas de prueba").font(.custom(JadeFontFamily.bricolage, size: 30, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                Text("Una etiqueta familiar la ve la otra persona; una personal, no. Crea una y comprueba en el otro iPhone.")
                    .font(.jade(.callout)).foregroundStyle(JadeColor.textTertiary)
                ScopeToggle(scope: $ambito)
                JadeTextField("Nombre de la etiqueta", text: $nombre, capitalization: .sentences)
                JadeButton("Añadir etiqueta") { crear() }.disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty)
                if errorLocal { Text("No se ha podido guardar en este iPhone.").font(.jade(.footnote)).foregroundStyle(JadeColor.danger) }

                if !cargado {
                    LoadingState(rows: 2)
                } else if etiquetas.isEmpty {
                    EmptyState(symbol: "tag", title: "Todavía no hay etiquetas", message: "Añade la primera arriba.")
                } else {
                    ForEach(etiquetas) { tag in fila(tag) }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin)
            .padding(.top, JadeSpacing.lg)
            .padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.sincronizar() }
        .task { try? await Task.sleep(for: .milliseconds(150)); cargado = true }
    }

    private func fila(_ tag: JadeCore.Tag) -> some View {
        VStack(spacing: JadeSpacing.xs) {
            JadeCard {
                HStack(spacing: JadeSpacing.sm) {
                    Circle().fill(Color(hexString: tag.color)).frame(width: 14, height: 14).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: 1.5) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: tag.name).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                        HStack(spacing: JadeSpacing.xs) {
                            ScopeBadge(tag.scope == .personal ? .personal : .family)
                            if tag.pendingSync { PendingSyncIcon() }
                        }
                    }
                    Spacer()
                    Button(role: .destructive) { borrar(tag) } label: {
                        Image(systemName: "trash").font(.system(size: 16, weight: .semibold)).foregroundStyle(JadeColor.danger)
                            .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                    }
                    .accessibilityLabel("Borrar \(tag.name)")
                }
            }
            if tag.hasConflict, let servidor = tag.conflictServerCopy {
                ConflictBanner(
                    title: "La otra persona también cambió «\(tag.name)»",
                    mine: tag.name, theirs: servidor.data["name"]?.stringValue ?? "",
                    keepMine: { Task { await model.resolverConflicto(tag.id, conservarMia: true) } },
                    useTheirs: { Task { await model.resolverConflicto(tag.id, conservarMia: false) } }
                )
            }
        }
    }

    private func repo() -> TagsRepository? {
        guard let id = model.perfil?.userId, let uuid = UUID(uuidString: id) else { return nil }
        return TagsRepository(context: model.container.mainContext, currentUserId: uuid)
    }

    private func crear() {
        let colores = ["#3E8E6B", "#D9822B", "#B4CEDA", "#E9BFCB", "#F2C85B"]
        do {
            try repo()?.create(name: nombre.trimmingCharacters(in: .whitespaces), color: colores.randomElement() ?? "#3E8E6B", scope: ambito == .personal ? .personal : .family)
            nombre = ""; errorLocal = false
            model.actualizarPendientes(); model.pedirSync()
        } catch { errorLocal = true }
    }

    private func borrar(_ tag: JadeCore.Tag) {
        do { try repo()?.delete(tag); model.actualizarPendientes(); model.pedirSync() } catch { errorLocal = true }
    }
}
