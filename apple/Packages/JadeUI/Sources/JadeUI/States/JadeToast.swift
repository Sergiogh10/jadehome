import SwiftUI

/// Confirmación breve («Guardado») con acción opcional «Deshacer».
public struct JadeToast: View {
    private let message: LocalizedStringKey
    private let undoTitle: LocalizedStringKey?
    private let undo: (@MainActor () -> Void)?

    public init(_ message: LocalizedStringKey, undoTitle: LocalizedStringKey? = nil, undo: (@MainActor () -> Void)? = nil) {
        self.message = message
        self.undoTitle = undoTitle
        self.undo = undo
    }

    public var body: some View {
        HStack(spacing: JadeSpacing.sm) {
            Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(JadeColor.lime).accessibilityHidden(true)
            Text(message).font(.jade(.footnote).weight(.bold)).foregroundStyle(JadeColor.cream)
            Spacer(minLength: 0)
            if let undoTitle, let undo {
                Button(action: undo) {
                    Text(undoTitle).font(.jade(.footnote).weight(.heavy)).foregroundStyle(JadeColor.lime)
                        .frame(minWidth: JadeMetrics.minTapTarget, minHeight: JadeMetrics.minTapTarget)
                }
            }
        }
        .padding(.horizontal, JadeSpacing.md)
        .frame(minHeight: JadeMetrics.minTapTarget)
        .background(JadeColor.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .sensoryFeedback(.success, trigger: true)
    }
}
