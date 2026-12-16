import JadeUI
import SwiftUI
import VisionKit

/// Lee un código de barras con la cámara (VisionKit). Sin servicios externos: el código se busca en el catálogo propio.
/// Donde no hay cámara (simulador) o no se ha dado permiso, queda la entrada a mano.
struct BarcodeScannerView: View {
    @Environment(\.dismiss) private var dismiss
    let alLeer: (String) -> Void
    @State private var manual = ""

    private var hayCamara: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            Text("Escanear código").font(.jade(.title1)).foregroundStyle(JadeColor.text)
            if hayCamara {
                Escaner { codigo in alLeer(codigo); dismiss() }
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: JadeMetrics.radiusCard))
                    .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusCard).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                    .accessibilityLabel("Cámara para leer el código de barras")
            } else {
                Text("La cámara no está disponible. Escribe el código que aparece bajo las barras.")
                    .font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
            }
            JadeTextField("Código de barras", text: $manual, keyboard: .numberPad)
            JadeButton("Usar este código") { alLeer(manual.trimmingCharacters(in: .whitespaces)); dismiss() }
                .disabled(manual.trimmingCharacters(in: .whitespaces).isEmpty)
            Spacer()
        }
        .padding(JadeSpacing.screenMargin)
        .background(JadeColor.bg)
        .presentationDetents([.large])
    }
}

private struct Escaner: UIViewControllerRepresentable {
    let alLeer: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let v = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128, .qr])],
            qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true
        )
        v.delegate = context.coordinator
        try? v.startScanning()
        return v
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}
    func makeCoordinator() -> Coordinador { Coordinador(alLeer: alLeer) }

    final class Coordinador: NSObject, DataScannerViewControllerDelegate {
        let alLeer: (String) -> Void
        private var leido = false
        init(alLeer: @escaping (String) -> Void) { self.alLeer = alLeer }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !leido else { return }
            for item in addedItems {
                if case .barcode(let b) = item, let valor = b.payloadStringValue {
                    leido = true
                    scanner.stopScanning()
                    alLeer(valor)
                    return
                }
            }
        }
    }
}
