import UIKit

final class PasswordRevealButton: UIControl, Themed {

    private static let size = CGSize(width: 40, height: 44)

    private let glyph = EyeGlyphView()
    private weak var field: UITextField?

    static func attach(to field: UITextField) {
        let button = PasswordRevealButton(field: field)
        field.isSecureTextEntry = true
        field.clearButtonMode = .never
        field.rightView = button
        field.rightViewMode = .always
        button.render()
    }

    private init(field: UITextField) {
        self.field = field
        super.init(frame: CGRect(origin: .zero, size: PasswordRevealButton.size))
        isAccessibilityElement = true
        accessibilityTraits = .button

        glyph.isUserInteractionEnabled = false
        glyph.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glyph)

        NSLayoutConstraint.activate([
            glyph.centerXAnchor.constraint(equalTo: centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: glyph.glyphSize.width),
            glyph.heightAnchor.constraint(equalToConstant: glyph.glyphSize.height)
        ])

        addTarget(self, action: #selector(toggle), for: .touchUpInside)
        applyTheme(Theme.palette)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: CGSize {
        return PasswordRevealButton.size
    }

    override var isHighlighted: Bool {
        didSet { glyph.alpha = isHighlighted ? 0.4 : 1 }
    }

    func applyTheme(_ palette: ThemePalette) {
        glyph.color = palette.textSecondary
    }

    @objc private func toggle() {
        guard let field = field else { return }
        let text = field.text ?? ""
        field.isSecureTextEntry.toggle()

        if field.isFirstResponder {
            if field.isSecureTextEntry, !text.isEmpty {
                keepTextOnNextKeystroke(field, text: text)
            }
            field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
        }
        render()
    }

    private func keepTextOnNextKeystroke(_ field: UITextField, text: String) {
        field.deleteBackward()
        guard let all = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument) else { return }
        field.replace(all, withText: text)
    }

    private func render() {
        let isRevealed = field?.isSecureTextEntry == false
        glyph.isSlashed = isRevealed
        accessibilityLabel = isRevealed ? "Hide password" : "Show password"
    }
}
