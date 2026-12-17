import JadeCore
import JadeUI
import SwiftUI
import UIKit

/// Muestra una foto: la local si está y, si no, la descarga y la guarda.
struct FotoDeseo: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    var simbolo = "photo"
    @State private var imagen: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let imagen { Image(uiImage: imagen).resizable().scaledToFill() }
                else { Image(systemName: simbolo).font(.system(size: 28, weight: .semibold)).foregroundStyle(JadeColor.ink) }
            }
            .clipShape(RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
            .accessibilityHidden(true)
            .task(id: id) { imagen = await model.foto(id) }
    }
}

extension AppModel {
    func foto(_ id: UUID) async -> UIImage? {
        let almacen = FotosLocales()
        if let d = almacen.leer(id) { return UIImage(data: d) }
        guard let d = try? await api.descargarFoto(id: id) else { return nil }
        try? almacen.guardar(d, id: id)
        return UIImage(data: d)
    }
}

enum Fotografia {
    /// Reduce a 1600 px de lado y vuelve a codificar: así se pierden la ubicación y el resto de metadatos.
    static func preparar(_ datos: Data) -> Data? {
        guard let original = UIImage(data: datos), original.size.width > 0, original.size.height > 0 else { return nil }
        let escala = min(1, 1600 / max(original.size.width, original.size.height))
        let tamano = CGSize(width: original.size.width * escala, height: original.size.height * escala)
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        formato.opaque = true
        return UIGraphicsImageRenderer(size: tamano, format: formato).jpegData(withCompressionQuality: 0.8) { _ in original.draw(in: CGRect(origin: .zero, size: tamano)) }
    }
}
