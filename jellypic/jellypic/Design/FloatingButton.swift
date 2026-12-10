import UIKit

// LEGACY(ios12): every GlyphView subclass below is a hand-drawn CAShapeLayer because SF Symbols are iOS 13+. Freed at iOS 13.
class GlyphView: UIView {

    override class var layerClass: AnyClass {
        return CAShapeLayer.self
    }

    var color: UIColor = .black {
        didSet { applyColor() }
    }

    var naturalSize: CGSize {
        return CGSize(width: 18, height: 18)
    }

    var glyphSize: CGSize {
        return sizeOverride ?? naturalSize
    }

    var strokeWidth: CGFloat {
        return 0
    }

    private var sizeOverride: CGSize?

    private var shapeLayer: CAShapeLayer {
        return layer as! CAShapeLayer
    }

    init(size: CGSize) {
        sizeOverride = size
        super.init(frame: .zero)
        configureLayer()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureLayer()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: CGSize {
        return glyphSize
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        shapeLayer.path = path(in: bounds).cgPath
    }

    func path(in rect: CGRect) -> UIBezierPath {
        return UIBezierPath()
    }

    func designSpace(of rect: CGRect, width: CGFloat, height: CGFloat) -> (CGFloat, CGFloat) -> CGPoint {
        return { x, y in
            CGPoint(x: rect.minX + x * rect.width / width, y: rect.minY + y * rect.height / height)
        }
    }

    private func configureLayer() {
        backgroundColor = .clear
        shapeLayer.lineCap = .round
        shapeLayer.lineJoin = .round
        shapeLayer.lineWidth = strokeWidth
        applyColor()
    }

    private func applyColor() {
        let stroked = strokeWidth > 0
        shapeLayer.fillColor = stroked ? UIColor.clear.cgColor : color.cgColor
        shapeLayer.strokeColor = stroked ? color.cgColor : UIColor.clear.cgColor
    }
}

final class MoreGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 16, height: 3.2)
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let diameter = min(rect.height, rect.width / 4)
        guard diameter > 0 else { return UIBezierPath() }

        let spacing = (rect.width - diameter * 3) / 2
        let path = UIBezierPath()
        for index in 0..<3 {
            let origin = CGPoint(x: CGFloat(index) * (diameter + spacing),
                                 y: (rect.height - diameter) / 2)
            path.append(UIBezierPath(ovalIn: CGRect(origin: origin,
                                                    size: CGSize(width: diameter, height: diameter))))
        }
        return path
    }
}

final class HandleGlyphView: GlyphView {

    private static let barThickness: CGFloat = 2

    override var naturalSize: CGSize {
        return CGSize(width: 10, height: 11)
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let thickness = min(HandleGlyphView.barThickness, rect.height / 3)
        guard thickness > 0 else { return UIBezierPath() }

        let spacing = (rect.height - thickness * 3) / 2
        let path = UIBezierPath()
        for index in 0..<3 {
            let bar = CGRect(x: rect.minX,
                             y: rect.minY + CGFloat(index) * (thickness + spacing),
                             width: rect.width,
                             height: thickness)
            path.append(UIBezierPath(roundedRect: bar, cornerRadius: thickness / 2))
        }
        return path
    }
}

final class ShareGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 13, height: 15)
    }

    override var strokeWidth: CGFloat {
        return 1.5
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let point = designSpace(of: rect, width: 17, height: 20)
        let path = UIBezierPath()
        path.move(to: point(5.2, 7.8))
        path.addLine(to: point(3.8, 7.8))
        path.addQuadCurve(to: point(1.8, 9.8), controlPoint: point(1.8, 7.8))
        path.addLine(to: point(1.8, 16.8))
        path.addQuadCurve(to: point(3.8, 18.8), controlPoint: point(1.8, 18.8))
        path.addLine(to: point(13.2, 18.8))
        path.addQuadCurve(to: point(15.2, 16.8), controlPoint: point(15.2, 18.8))
        path.addLine(to: point(15.2, 9.8))
        path.addQuadCurve(to: point(13.2, 7.8), controlPoint: point(15.2, 7.8))
        path.addLine(to: point(11.8, 7.8))

        path.move(to: point(8.5, 1.2))
        path.addLine(to: point(8.5, 12.2))

        path.move(to: point(5.4, 4.3))
        path.addLine(to: point(8.5, 1.2))
        path.addLine(to: point(11.6, 4.3))
        return path
    }
}

final class TrashGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 13, height: 15)
    }

    override var strokeWidth: CGFloat {
        return 1.5
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let point = designSpace(of: rect, width: 17, height: 19)
        let path = UIBezierPath()
        path.move(to: point(1.2, 4.4))
        path.addLine(to: point(15.8, 4.4))

        path.move(to: point(6, 4.4))
        path.addLine(to: point(6, 2.6))
        path.addQuadCurve(to: point(7.2, 1.4), controlPoint: point(6, 1.4))
        path.addLine(to: point(9.8, 1.4))
        path.addQuadCurve(to: point(11, 2.6), controlPoint: point(11, 1.4))
        path.addLine(to: point(11, 4.4))

        path.move(to: point(2.8, 4.4))
        path.addLine(to: point(3.7, 16.1))
        path.addQuadCurve(to: point(5.7, 17.9), controlPoint: point(3.85, 17.9))
        path.addLine(to: point(11.3, 17.9))
        path.addQuadCurve(to: point(13.3, 16.1), controlPoint: point(13.15, 17.9))
        path.addLine(to: point(14.2, 4.4))
        return path
    }
}

final class StopGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 10, height: 10)
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        return UIBezierPath(roundedRect: rect, cornerRadius: 2)
    }
}

final class PersonGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 18, height: 18)
    }

    override var strokeWidth: CGFloat {
        return 1.5
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let box = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
        let center = CGPoint(x: box.midX, y: box.midY)
        let radius = box.width / 2

        let path = UIBezierPath(arcCenter: center,
                                radius: radius,
                                startAngle: 0,
                                endAngle: .pi * 2,
                                clockwise: true)
        path.append(UIBezierPath(arcCenter: CGPoint(x: center.x, y: center.y - radius * 0.083),
                                 radius: radius * 0.417,
                                 startAngle: 0,
                                 endAngle: .pi * 2,
                                 clockwise: true))

        let shouldersOffset = radius * 1.083
        let shouldersRadius = radius * 0.748
        let inner = radius - strokeWidth / 2
        let meetY = (shouldersOffset * shouldersOffset + inner * inner
                     - shouldersRadius * shouldersRadius) / (2 * shouldersOffset)
        let meetX = sqrt(max(inner * inner - meetY * meetY, 0))

        path.append(UIBezierPath(arcCenter: CGPoint(x: center.x, y: center.y + shouldersOffset),
                                 radius: shouldersRadius,
                                 startAngle: atan2(meetY - shouldersOffset, -meetX),
                                 endAngle: atan2(meetY - shouldersOffset, meetX),
                                 clockwise: true))
        return path
    }
}

final class MapGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 18, height: 16)
    }

    override var strokeWidth: CGFloat {
        return 1.5
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let box = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
        let fold = box.height * 0.2
        let left = box.minX + box.width / 3
        let right = box.minX + box.width * 2 / 3

        let path = UIBezierPath()
        path.move(to: CGPoint(x: box.minX, y: box.minY + fold))
        path.addLine(to: CGPoint(x: left, y: box.minY))
        path.addLine(to: CGPoint(x: right, y: box.minY + fold))
        path.addLine(to: CGPoint(x: box.maxX, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.maxY - fold))
        path.addLine(to: CGPoint(x: right, y: box.maxY))
        path.addLine(to: CGPoint(x: left, y: box.maxY - fold))
        path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
        path.close()

        path.move(to: CGPoint(x: left, y: box.minY))
        path.addLine(to: CGPoint(x: left, y: box.maxY - fold))

        path.move(to: CGPoint(x: right, y: box.minY + fold))
        path.addLine(to: CGPoint(x: right, y: box.maxY))
        return path
    }
}

final class ChevronGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 7, height: 12)
    }

    override var strokeWidth: CGFloat {
        return 2
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let box = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: box.minX, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.midY))
        path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
        return path
    }
}

final class BackGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 7, height: 12)
    }

    override var strokeWidth: CGFloat {
        return 1.7
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let box = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: box.maxX, y: box.minY))
        path.addLine(to: CGPoint(x: box.minX, y: box.midY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        return path
    }
}

final class CloseGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 12, height: 12)
    }

    override var strokeWidth: CGFloat {
        return 1.7
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let box = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: box.minX, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        path.move(to: CGPoint(x: box.maxX, y: box.minY))
        path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
        return path
    }
}

final class ExclamationGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 2, height: 12)
    }

    override var strokeWidth: CGFloat {
        return 2
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY + 1))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 5))
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY - 1))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 0.99))
        return path
    }
}

final class ExternalLinkGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 11, height: 11)
    }

    override var strokeWidth: CGFloat {
        return 1.5
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let box = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: box.minX, y: box.maxY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.minY))
        path.move(to: CGPoint(x: box.minX + box.width * 0.35, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.minY + box.height * 0.65))
        return path
    }
}

final class EyeGlyphView: GlyphView {

    var isSlashed = false {
        didSet { setNeedsLayout() }
    }

    override var naturalSize: CGSize {
        return CGSize(width: 20, height: 16)
    }

    override var strokeWidth: CGFloat {
        return 1.5
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let inset = strokeWidth / 2
        let eyeHeight = rect.height * 0.75
        let eye = CGRect(x: rect.minX + inset,
                         y: rect.midY - eyeHeight / 2,
                         width: rect.width - inset * 2,
                         height: eyeHeight)
        let lidTop = (4 * eye.minY - eye.midY) / 3
        let lidBottom = (4 * eye.maxY - eye.midY) / 3
        let near = eye.minX + eye.width * 0.25
        let far = eye.maxX - eye.width * 0.25

        let path = UIBezierPath()
        path.move(to: CGPoint(x: eye.minX, y: eye.midY))
        path.addCurve(to: CGPoint(x: eye.maxX, y: eye.midY),
                      controlPoint1: CGPoint(x: near, y: lidTop),
                      controlPoint2: CGPoint(x: far, y: lidTop))
        path.addCurve(to: CGPoint(x: eye.minX, y: eye.midY),
                      controlPoint1: CGPoint(x: far, y: lidBottom),
                      controlPoint2: CGPoint(x: near, y: lidBottom))
        path.close()

        let pupil = eye.height * 0.25
        path.append(UIBezierPath(ovalIn: CGRect(x: eye.midX - pupil,
                                                y: eye.midY - pupil,
                                                width: pupil * 2,
                                                height: pupil * 2)))

        guard isSlashed else { return path }
        path.move(to: CGPoint(x: eye.minX + 2, y: rect.maxY - inset))
        path.addLine(to: CGPoint(x: eye.maxX - 2, y: rect.minY + inset))
        return path
    }
}

final class PlusGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 14, height: 14)
    }

    override var strokeWidth: CGFloat {
        return 1.5
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let box = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: box.minX, y: box.midY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.midY))
        path.move(to: CGPoint(x: box.midX, y: box.minY))
        path.addLine(to: CGPoint(x: box.midX, y: box.maxY))
        return path
    }
}

final class UpArrowGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 12, height: 14)
    }

    override var strokeWidth: CGFloat {
        return 1.8
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let box = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: box.midX, y: box.maxY))
        path.addLine(to: CGPoint(x: box.midX, y: box.minY))
        path.move(to: CGPoint(x: box.minX, y: box.minY + box.width / 2))
        path.addLine(to: CGPoint(x: box.midX, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.minY + box.width / 2))
        return path
    }
}

final class BrokenImageGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 24, height: 24)
    }

    override var strokeWidth: CGFloat {
        return 1.5
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let box = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
        let path = UIBezierPath(roundedRect: box, cornerRadius: box.width * 0.18)
        path.move(to: CGPoint(x: box.minX, y: box.maxY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.minY))
        return path
    }
}

final class PlayGlyphView: GlyphView {

    override var naturalSize: CGSize {
        return CGSize(width: 20, height: 22)
    }

    override func path(in rect: CGRect) -> UIBezierPath {
        let nudge = rect.width * 0.08
        let top = CGPoint(x: rect.minX + nudge, y: rect.minY)
        let tip = CGPoint(x: rect.maxX, y: rect.midY)
        let bottom = CGPoint(x: rect.minX + nudge, y: rect.maxY)
        let radius = rect.width * 0.12

        let path = CGMutablePath()
        path.move(to: CGPoint(x: top.x, y: rect.midY))
        path.addArc(tangent1End: top, tangent2End: tip, radius: radius)
        path.addArc(tangent1End: tip, tangent2End: bottom, radius: radius)
        path.addArc(tangent1End: bottom, tangent2End: top, radius: radius)
        path.closeSubpath()
        return UIBezierPath(cgPath: path)
    }
}

final class GlyphButton: UIControl, Themed {

    static let side: CGFloat = 44
    static let discDiameter: CGFloat = 30

    private let disc = SquircleView()
    private let glyph: GlyphView

    var touchInsets = UIEdgeInsets(top: 0, left: -2, bottom: 0, right: -2)

    init(glyph: GlyphView, label: String) {
        self.glyph = glyph
        super.init(frame: .zero)
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityLabel = label
        accessibilityTraits = .button

        disc.isCapsule = true
        disc.isUserInteractionEnabled = false
        disc.translatesAutoresizingMaskIntoConstraints = false
        addSubview(disc)

        glyph.isUserInteractionEnabled = false
        glyph.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glyph)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: GlyphButton.side),
            heightAnchor.constraint(equalToConstant: GlyphButton.side),

            disc.centerXAnchor.constraint(equalTo: centerXAnchor),
            disc.centerYAnchor.constraint(equalTo: centerYAnchor),
            disc.widthAnchor.constraint(equalToConstant: GlyphButton.discDiameter),
            disc.heightAnchor.constraint(equalToConstant: GlyphButton.discDiameter),

            glyph.centerXAnchor.constraint(equalTo: centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: glyph.glyphSize.width),
            glyph.heightAnchor.constraint(equalToConstant: glyph.glyphSize.height)
        ])

        applyTheme(Theme.palette)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return bounds.inset(by: touchInsets).contains(point)
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.5 : 1 }
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get { return isEnabled ? super.accessibilityTraits : super.accessibilityTraits.union(.notEnabled) }
        set { super.accessibilityTraits = newValue }
    }

    func applyTheme(_ palette: ThemePalette) {
        disc.fillColor = palette.discFill
        glyph.color = palette.textSecondary
    }
}

final class FloatingButton: UIControl, Themed {

    static let restingOpacity: CGFloat = 0.92
    static let dimmedGlyphOpacity: CGFloat = 0.3

    private let surface = SquircleView()
    private let glyph: GlyphView
    private var palette = Theme.palette

    var touchInsets = UIEdgeInsets(top: -2, left: -2, bottom: -2, right: -2)

    init(glyph: GlyphView = MoreGlyphView(), diameter: CGFloat = 36, label: String) {
        self.glyph = glyph
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = label
        accessibilityTraits = .button

        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .vertical)

        surface.isCapsule = true
        surface.strokeWidth = 0.5
        surface.isUserInteractionEnabled = false
        surface.translatesAutoresizingMaskIntoConstraints = false
        addSubview(surface)

        glyph.isUserInteractionEnabled = false
        glyph.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glyph)

        NSLayoutConstraint.activate([
            surface.centerXAnchor.constraint(equalTo: centerXAnchor),
            surface.centerYAnchor.constraint(equalTo: centerYAnchor),
            surface.widthAnchor.constraint(equalToConstant: diameter),
            surface.heightAnchor.constraint(equalToConstant: diameter),

            glyph.centerXAnchor.constraint(equalTo: centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: glyph.glyphSize.width),
            glyph.heightAnchor.constraint(equalToConstant: glyph.glyphSize.height)
        ])

        applyTheme(palette)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: CGSize {
        return CGSize(width: 44, height: 44)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return bounds.inset(by: touchInsets).contains(point)
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get {
            return isEnabled && !isDimmed
                ? super.accessibilityTraits
                : super.accessibilityTraits.union(.notEnabled)
        }
        set { super.accessibilityTraits = newValue }
    }

    var isDimmed = false {
        didSet {
            guard isDimmed != oldValue else { return }
            UIView.animate(withDuration: 0.2) {
                self.glyph.alpha = self.isDimmed ? FloatingButton.dimmedGlyphOpacity : 1
            }
        }
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            surface.fillColor = fill
            UIView.animate(withDuration: 0.12) {
                self.transform = self.isHighlighted
                    ? CGAffineTransform(scaleX: 0.94, y: 0.94)
                    : .identity
            }
        }
    }

    private var fill: UIColor {
        return isHighlighted
            ? palette.discFill
            : palette.surface.withAlphaComponent(FloatingButton.restingOpacity)
    }

    func applyTheme(_ palette: ThemePalette) {
        self.palette = palette
        surface.fillColor = fill
        surface.strokeColor = palette.hairline
        surface.applyFloatingShadow(palette)
        glyph.color = palette.textPrimary
    }
}
