import SwiftUI

/// Parche bordado de un país (lienzo `Patch`). Son bordados: sus colores no cambian en modo oscuro.
public struct PatchView: View {
    public enum Estado: Sendable { case desbloqueado, pendiente, deseado, proximo }

    private let codigo: String
    private let nombre: String
    private let size: CGFloat
    private let estado: Estado
    private let fisico: Bool

    public init(codigo: String, nombre: String, size: CGFloat = 96, estado: Estado = .desbloqueado, fisico: Bool = false) {
        self.codigo = codigo; self.nombre = nombre; self.size = size; self.estado = estado; self.fisico = fisico
    }

    public var body: some View {
        let arte = Parches.arte(codigo)
        Canvas { ctx, tamano in dibujar(arte, &ctx, escala: tamano.width / 120) }
            .frame(width: size, height: size)
            .grayscale(apagado ? 1 : 0)
            .opacity(apagado ? 0.42 : 1)
            .overlay(alignment: .topTrailing) {
                if estado == .proximo {
                    Text(verbatim: "PRÓXIMO").font(.system(size: 9, weight: .heavy)).foregroundStyle(JadeColor.ink).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(JadeColor.sun, in: Capsule()).overlay { Capsule().strokeBorder(JadeColor.ink, lineWidth: 2) }.fixedSize()
                }
            }
            .overlay(alignment: .bottomTrailing) { if fisico && estado == .desbloqueado { marca("checkmark", JadeColor.lime) } }
            .overlay(alignment: .topTrailing) { if estado == .deseado { marca("heart.fill", JadeColor.rose) } }
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: "Parche de \(nombre)"))
    }

    private var apagado: Bool { estado == .pendiente || estado == .deseado }

    private func marca(_ simbolo: String, _ fondo: Color) -> some View {
        Image(systemName: simbolo).font(.system(size: 11, weight: .heavy)).foregroundStyle(JadeColor.ink)
            .frame(width: 24, height: 24).background(fondo, in: Circle()).overlay { Circle().strokeBorder(JadeColor.ink, lineWidth: 2) }
    }

    private func dibujar(_ arte: Parches.Arte, _ ctx: inout GraphicsContext, escala: CGFloat) {
        ctx.scaleBy(x: escala, y: escala)
        bordar(arte, &ctx)
        let tinta = Color(hex: 0x1D2420)
        guard size >= 72 else { return }
        ctx.fill(TrazoSVG.path("M6 90 H114 L107 100 L114 110 H6 L13 100 Z"), with: .color(tinta))
        var texto = ctx.resolve(Text(verbatim: nombre.uppercased()).font(.custom(JadeFontFamily.bricolage, fixedSize: 10).weight(.heavy)).foregroundStyle(Color(hex: 0xFFF7E6)))
        let ancho = texto.measure(in: CGSize(width: 1000, height: 20)).width
        if ancho > 90 {
            texto = ctx.resolve(Text(verbatim: nombre.uppercased()).font(.custom(JadeFontFamily.bricolage, fixedSize: max(5, 10 * 90 / ancho)).weight(.heavy)).foregroundStyle(Color(hex: 0xFFF7E6)))
        }
        ctx.draw(texto, at: CGPoint(x: 60, y: 100))
    }
}

extension Color {
    fileprivate init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

/// Base bordada: sombra, fondo, capas, contorno y costura en un lienzo de 120 × 120.
private func bordar(_ arte: Parches.Arte, _ ctx: inout GraphicsContext) {
    let tinta = Color(hex: 0x1D2420)
    let forma = arte.forma.path
    ctx.fill(forma.applying(.init(translationX: 0, y: 4)), with: .color(tinta))
    ctx.fill(forma, with: .color(Color(hex: arte.fondo)))
    var dentro = ctx
    dentro.clip(to: forma)
    for capa in arte.capas { dentro.fill(capa.figura.path, with: .color(Color(hex: capa.color).opacity(capa.opacidad))) }
    ctx.stroke(forma, with: .color(tinta), lineWidth: 4)
    let costura = forma.applying(CGAffineTransform(translationX: 60, y: 60).scaledBy(x: 0.88, y: 0.88).translatedBy(x: -60, y: -60))
    ctx.stroke(costura, with: .color(Color(hex: arte.costura)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [3.2, 2.6]))
}

/// Medalla de un logro (lienzo `MedallasLogros`). Sin conseguir se ve en gris.
public struct MedalView: View {
    private let clave: String
    private let size: CGFloat
    private let conseguida: Bool

    public init(clave: String, size: CGFloat = 84, conseguida: Bool = true) {
        self.clave = clave; self.size = size; self.conseguida = conseguida
    }

    public var body: some View {
        Canvas { ctx, tamano in
            guard let arte = Parches.medalla(clave) else { return }
            ctx.scaleBy(x: tamano.width / 120, y: tamano.width / 120)
            bordar(arte, &ctx)
        }
        .frame(width: size, height: size)
        .grayscale(conseguida ? 0 : 1)
        .opacity(conseguida ? 1 : 0.42)
        .accessibilityHidden(true)
    }
}
