import JadeCore
import JadeUI
import SwiftUI

extension AppModel {
    /// Repositorio de la compra sobre el contexto principal (la vista nunca escribe en SwiftData directamente).
    @MainActor func repoCompra() -> ShoppingRepository? {
        guard let id = perfil?.userId, let uuid = UUID(uuidString: id) else { return nil }
        return ShoppingRepository(context: container.mainContext, currentUserId: uuid)
    }

    /// Inicial de quien añadió o compró algo, y su color.
    func inicial(de id: UUID?) -> (letra: String, color: Color)? {
        guard let id, let m = perfil?.miembros.first(where: { $0.id.lowercased() == id.uuidString.lowercased() }) else { return nil }
        return (String(m.nombre.prefix(1)).uppercased(), Color(hexString: m.color))
    }
}

/// Texto «1,5 kg» / «6 uds» con números en formato español.
func cantidadTexto(_ a: ShoppingItem) -> String {
    guard let q = a.quantity else { return a.unit ?? "" }
    let n = q.formatted(.number.locale(Locale(identifier: "es_ES")).precision(.fractionLength(0...3)))
    return [n, a.unit].compactMap { $0 }.joined(separator: " ")
}

struct GrupoCompra: Identifiable {
    let nombre: String
    let articulos: [ShoppingItem]
    var id: String { nombre }
}

/// Agrupa por categoría siguiendo el orden de pasillos de la tienda; lo ya cogido queda al final de cada grupo.
func agrupar(_ articulos: [ShoppingItem], orden: [String]) -> [GrupoCompra] {
    let sin = String(localized: "Sin categoría")
    let porCategoria = Dictionary(grouping: articulos) { ($0.category?.isEmpty == false ? $0.category : nil) ?? sin }
    return porCategoria
        .map { GrupoCompra(nombre: $0.key, articulos: $0.value.sorted { ($0.isChecked ? 1 : 0, $0.position) < ($1.isChecked ? 1 : 0, $1.position) }) }
        .sorted {
            let a = orden.firstIndex(of: $0.nombre) ?? (orden.count + (($0.nombre == sin) ? 1 : 0)), b = orden.firstIndex(of: $1.nombre) ?? (orden.count + (($1.nombre == sin) ? 1 : 0))
            return a == b ? $0.nombre < $1.nombre : a < b
        }
}

extension AppModel {
    @MainActor func repoDespensa() -> PantryRepository? {
        guard let id = perfil?.userId, let uuid = UUID(uuidString: id) else { return nil }
        return PantryRepository(context: container.mainContext, currentUserId: uuid)
    }
}

/// Cabecera de los módulos del área Familia: botón para volver, título y ámbito.
struct CabeceraModulo: View {
    @Environment(\.dismiss) private var dismiss
    let titulo: LocalizedStringKey
    /// `nil` oculta la etiqueta (módulos que mezclan lo personal y lo familiar).
    var ambito: JadeScope? = .family

    var body: some View {
        HStack(spacing: JadeSpacing.sm) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 18, weight: .heavy)).foregroundStyle(JadeColor.ink)
                    .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                    .background(JadeColor.surface, in: Circle()).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            }
            .accessibilityLabel("Volver")
            Text(titulo).font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                .lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            if let ambito { ScopeBadge(ambito) }
        }
    }
}

extension AppModel {
    @MainActor func repoTareas() -> TasksRepository? {
        guard let id = perfil?.userId, let uuid = UUID(uuidString: id) else { return nil }
        return TasksRepository(context: container.mainContext, currentUserId: uuid)
    }
    var yoId: UUID? { perfil.flatMap { UUID(uuidString: $0.userId) } }
    var integrantes: [Miembro] { perfil?.miembros ?? [] }
    func nombre(de id: UUID?) -> String? {
        guard let id else { return nil }
        return integrantes.first { $0.id.lowercased() == id.uuidString.lowercased() }?.nombre
    }
}

extension AppModel {
    @MainActor func repoMascota() -> PetRepository? {
        guard let id = yoId else { return nil }
        return PetRepository(context: container.mainContext, currentUserId: id)
    }
}
