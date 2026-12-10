import UIKit

final class SyncBannerView: UIView, Themed {

    enum Accessory {
        case none
        case spinner
        case alert
    }

    private static let accessorySide: CGFloat = 14
    private static let accessoryGap: CGFloat = 8

    private let surface = SquircleView()
    private let label = UILabel()
    private let spinner = UIActivityIndicatorView(style: .white)
    private let alertMark = ExclamationGlyphView()

    private var spinnerWidth: NSLayoutConstraint!
    private var spinnerGap: NSLayoutConstraint!

    var onTap: (() -> Void)?

    var accessory: Accessory = .spinner {
        didSet {
            guard accessory != oldValue else { return }
            renderAccessory()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        surface.translatesAutoresizingMaskIntoConstraints = false
        surface.isCapsule = true
        surface.strokeWidth = 0.5
        addSubview(surface)

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))

        spinner.hidesWhenStopped = false
        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(spinner)

        alertMark.isHidden = true
        alertMark.isUserInteractionEnabled = false
        alertMark.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(alertMark)

        label.font = Typography.caption
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 2
        label.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(label)

        spinnerWidth = spinner.widthAnchor.constraint(equalToConstant: SyncBannerView.accessorySide)
        spinnerGap = label.leadingAnchor.constraint(equalTo: spinner.trailingAnchor,
                                                    constant: SyncBannerView.accessoryGap)

        NSLayoutConstraint.activate([
            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor),

            spinner.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 12),
            spinner.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
            spinnerWidth,
            spinner.heightAnchor.constraint(equalToConstant: SyncBannerView.accessorySide),

            alertMark.centerXAnchor.constraint(equalTo: spinner.centerXAnchor),
            alertMark.centerYAnchor.constraint(equalTo: spinner.centerYAnchor),
            alertMark.widthAnchor.constraint(equalToConstant: alertMark.glyphSize.width),
            alertMark.heightAnchor.constraint(equalToConstant: alertMark.glyphSize.height),

            spinnerGap,
            label.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -14),
            label.topAnchor.constraint(equalTo: surface.topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -8)
        ])

        applyTheme(Theme.palette)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var text: String? {
        get { return label.text }
        set { label.text = newValue }
    }

    @objc private func handleTap() {
        onTap?()
    }

    private func renderAccessory() {
        let isSpinning = accessory == .spinner
        spinner.isHidden = !isSpinning
        if isSpinning {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        alertMark.isHidden = accessory != .alert

        let hasAccessory = accessory != .none
        spinnerWidth.constant = hasAccessory ? SyncBannerView.accessorySide : 0
        spinnerGap.constant = hasAccessory ? SyncBannerView.accessoryGap : 0
    }

    func applyTheme(_ palette: ThemePalette) {
        surface.fillColor = palette.surface
        surface.strokeColor = palette.hairline
        surface.applyFloatingShadow(palette)
        label.textColor = palette.textSecondary
        // LEGACY(ios12): UIActivityIndicatorView.Style.medium is iOS 13+, so the colour is set rather than the style. Freed at iOS 13.
        spinner.color = palette.textSecondary
        alertMark.color = palette.danger
    }
}
