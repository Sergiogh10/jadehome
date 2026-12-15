import SwiftUI
import UIKit
import UniformTypeIdentifiers
import JadeUI

/// Share Extension de prueba (Fase 0): recibe un enlace o texto y lo «guarda» en el App Group.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let model = ShareModel(
            cerrar: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) },
            cancelar: { [weak self] in
                self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            }
        )
        let host = UIHostingController(rootView: ShareView(model: model))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        Task { @MainActor in await model.cargar(items) }
    }
}

@MainActor
@Observable
final class ShareModel {
    var titulo = ""
    var detalle = ""
    var guardado: String?
    let cerrar: () -> Void
    let cancelar: () -> Void

    init(cerrar: @escaping () -> Void, cancelar: @escaping () -> Void) {
        self.cerrar = cerrar
        self.cancelar = cancelar
    }

    var grupoDisponible: Bool { JadeAppGroup.isAvailable }

    func cargar(_ items: [NSExtensionItem]) async {
        let providers = items.flatMap { $0.attachments ?? [] }
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                titulo = url.host(percentEncoded: false) ?? url.absoluteString
                detalle = url.absoluteString
                return
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
               let texto = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                titulo = String(texto.prefix(60))
                detalle = String(localized: "Texto")
                return
            }
        }
        titulo = String(localized: "Nada que compartir")
    }

    func guardar() {
        let ok = JadeAppGroup.write("Compartido: \(titulo)")
        guardado = ok
            ? String(localized: "Guardado en el App Group.")
            : String(localized: "No se pudo guardar: App Group no disponible.")
        if ok { Task { try? await Task.sleep(for: .seconds(1)); cerrar() } }
    }
}

struct ShareView: View {
    let model: ShareModel

    var body: some View {
        VStack(spacing: JadeSpacing.md) {
            cabecera
            JadeCard {
                VStack(alignment: .leading, spacing: JadeSpacing.xxs) {
                    Text(model.titulo).jadeFont(.bodyStrong).lineLimit(2)
                    Text(model.detalle).jadeFont(.footnote).foregroundStyle(JadeColor.textSecondary).lineLimit(2)
                }
            }
            Label(
                model.grupoDisponible ? "App Group disponible" : "Sin App Group",
                systemImage: model.grupoDisponible ? "checkmark.circle.fill" : "xmark.octagon.fill"
            )
            .jadeFont(.callout)
            if let guardado = model.guardado {
                Text(guardado).jadeFont(.footnote).foregroundStyle(JadeColor.textTertiary)
            }
            Spacer(minLength: 0)
            JadeButton("Guardar en JadeHome") { model.guardar() }
        }
        .padding(.horizontal, JadeSpacing.screenMargin)
        .padding(.top, JadeSpacing.sm)
        .padding(.bottom, JadeSpacing.xl)
        .foregroundStyle(JadeColor.text)
        .background(JadeColor.bg.ignoresSafeArea())
    }

    private var cabecera: some View {
        HStack {
            Button("Cancelar", action: model.cancelar)
                .jadeFont(.bodyStrong)
                .frame(minWidth: JadeMetrics.minTapTarget, minHeight: JadeMetrics.minTapTarget, alignment: .leading)
            Spacer()
            Text("JadeHome").font(.jade(.title3))
            Spacer()
            Color.clear.frame(width: 70, height: 1)
        }
    }
}
