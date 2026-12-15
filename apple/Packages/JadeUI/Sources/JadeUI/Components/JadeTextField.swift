import SwiftUI

/// Campo de texto con contorno de 2 pt. `secure` oculta lo escrito (contraseñas y códigos).
public struct JadeTextField: View {
    private let title: LocalizedStringKey
    @Binding private var text: String
    private let secure: Bool
    private let keyboard: UIKeyboardType
    private let contentType: UITextContentType?
    private let capitalization: TextInputAutocapitalization
    @FocusState private var focused: Bool

    public init(
        _ title: LocalizedStringKey,
        text: Binding<String>,
        secure: Bool = false,
        keyboard: UIKeyboardType = .default,
        contentType: UITextContentType? = nil,
        capitalization: TextInputAutocapitalization = .never
    ) {
        self.title = title
        self._text = text
        self.secure = secure
        self.keyboard = keyboard
        self.contentType = contentType
        self.capitalization = capitalization
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xxs) {
            Text(title).font(.jade(.label)).textCase(.uppercase).tracking(1).foregroundStyle(JadeColor.textSecondary)
            Group {
                if secure { SecureField("", text: $text) } else { TextField("", text: $text) }
            }
            .focused($focused)
            .font(.jade(.body))
            .foregroundStyle(JadeColor.text)
            .keyboardType(keyboard)
            .textContentType(contentType)
            .textInputAutocapitalization(capitalization)
            .autocorrectionDisabled()
            .padding(.horizontal, JadeSpacing.md)
            .frame(minHeight: JadeMetrics.buttonHeight)
            .background(JadeColor.surface, in: shape)
            .overlay { shape.strokeBorder(JadeColor.outline, lineWidth: focused ? 3 : JadeMetrics.borderWidth) }
        }
        .accessibilityElement(children: .contain)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton, style: .continuous) }
}

/// Círculo con la inicial; el color identifica a cada integrante.
public struct AvatarView: View {
    private let name: String
    private let tint: Color
    private let size: CGFloat

    public init(name: String, tint: Color = JadeColor.lime, size: CGFloat = 44) {
        self.name = name
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        Text(verbatim: String(name.prefix(1)).uppercased())
            .font(.custom(JadeFontFamily.bricolage, size: size * 0.45, relativeTo: .title2).weight(.heavy))
            .foregroundStyle(JadeColor.ink)
            .frame(width: size, height: size)
            .background(tint, in: Circle())
            .overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            .accessibilityHidden(true)
    }
}

extension Color {
    /// Color desde «#RRGGBB» (el que guarda el servidor para cada integrante).
    public init(hexString: String, fallback: Color = JadeColor.lime) {
        let limpio = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard limpio.count == 6, let valor = UInt32(limpio, radix: 16) else { self = fallback; return }
        self.init(uiColor: UIColor(hex: valor))
    }
}
