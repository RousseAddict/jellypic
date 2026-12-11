import UIKit

class CardSheetViewController: UIViewController {

    let card = SquircleView()
    let body = UIStackView()
    let footer = UIStackView()
    let closeButton = GlyphButton(glyph: CloseGlyphView(size: CGSize(width: 10, height: 10)), label: "Close")

    var onDismissed: (() -> Void)?

    private(set) var isDismissing = false

    var allowsUserDismissal = true {
        didSet { closeButton.isEnabled = allowsUserDismissal }
    }

    var isFullSheet: Bool {
        return traitCollection.verticalSizeClass == .compact
    }

    private static let overhang: CGFloat = 32
    private static let topGap: CGFloat = 64
    private static let discInset = (GlyphButton.side - GlyphButton.discDiameter) / 2

    private static var margin: CGFloat {
        let screen = UIScreen.main.bounds.size
        return min(screen.width, screen.height) < 375 ? 16 : 24
    }

    private static var sheetInset: CGFloat {
        return margin - discInset
    }

    private let dimming = UIView()
    private let sheet = UIStackView()
    private let header = UIStackView()
    private let accessories = UIStackView()
    private let scrollView = UIScrollView()

    private var bottomSheetConstraints: [NSLayoutConstraint] = []
    private var fullSheetConstraints: [NSLayoutConstraint] = []
    private var appliedFullSheet: Bool?
    private var fixedBodyHeight: NSLayoutConstraint?
    private var fitBodyHeight: NSLayoutConstraint?

    var sheetSpacing: CGFloat {
        get { return sheet.spacing }
        set { sheet.spacing = newValue }
    }

    var footerSpacing: CGFloat {
        get { return sheet.customSpacing(after: scrollView) }
        set { sheet.setCustomSpacing(newValue, after: scrollView) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildDimming()
        buildCard()
        buildSheet()
        buildModeConstraints()
        updateSheetMode()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateSheetMode()
    }

    func setHeaderView(_ view: UIView) {
        let holder = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(view)
        let inset = CardSheetViewController.discInset
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: holder.topAnchor, constant: inset),
            view.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: inset),
            view.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: holder.bottomAnchor)
        ])
        setHeaderBar(holder)
    }

    func setHeaderBar(_ view: UIView) {
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        header.insertArrangedSubview(view, at: 0)
    }

    func addAccessory(_ button: GlyphButton) {
        accessories.insertArrangedSubview(button, at: 0)
    }

    func setFixedBodyHeight(_ height: CGFloat) {
        fitBodyHeight?.isActive = false
        if let constraint = fixedBodyHeight {
            constraint.constant = height
            return
        }
        let constraint = scrollView.heightAnchor.constraint(equalToConstant: height)
        constraint.priority = UILayoutPriority(700)
        constraint.isActive = true
        fixedBodyHeight = constraint
    }

    func scrollBodyToTop() {
        scrollView.setContentOffset(.zero, animated: false)
    }

    func present(over parent: UIViewController) {
        parent.addChild(self)
        view.frame = parent.view.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        parent.view.addSubview(view)
        didMove(toParent: parent)

        view.layoutIfNeeded()
        card.transform = CGAffineTransform(translationX: 0, y: card.bounds.height)
        UIView.animate(withDuration: 0.34,
                       delay: 0,
                       usingSpringWithDamping: 0.9,
                       initialSpringVelocity: 0,
                       options: [.beginFromCurrentState],
                       animations: {
                        self.dimming.alpha = 1
                        self.card.transform = .identity
                       },
                       completion: nil)
    }

    @objc private func dismissCardByUser() {
        guard allowsUserDismissal else { return }
        dismissCard()
    }

    func dismissCard() {
        guard !isDismissing else { return }
        isDismissing = true
        view.endEditing(true)

        UIView.animate(withDuration: 0.26,
                       delay: 0,
                       options: [.beginFromCurrentState],
                       animations: {
                        self.dimming.alpha = 0
                        self.card.transform = CGAffineTransform(translationX: 0,
                                                                y: self.card.bounds.height)
                       },
                       completion: { _ in
                        self.detachFromParent()
                        self.onDismissed?()
                       })
    }

    func detachFromParent() {
        willMove(toParent: nil)
        view.removeFromSuperview()
        removeFromParent()
    }

    func applySheetPalette(_ palette: ThemePalette) {
        view.backgroundColor = .clear
        dimming.backgroundColor = UIColor(white: 0, alpha: 0.4)
        card.fillColor = palette.surface
        card.applyShadow(palette)
    }

    private func buildDimming() {
        dimming.alpha = 0
        dimming.translatesAutoresizingMaskIntoConstraints = false
        dimming.addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                            action: #selector(dismissCardByUser)))
        view.addSubview(dimming)

        NSLayoutConstraint.activate([
            dimming.topAnchor.constraint(equalTo: view.topAnchor),
            dimming.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dimming.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dimming.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func buildCard() {
        card.cornerRadius = 32
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(dismissCardByUser))
        swipe.direction = .down
        card.addGestureRecognizer(swipe)

        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            card.bottomAnchor.constraint(equalTo: view.bottomAnchor,
                                         constant: CardSheetViewController.overhang)
        ])
    }

    private func buildSheet() {
        closeButton.addTarget(self, action: #selector(dismissCardByUser), for: .touchUpInside)

        accessories.axis = .horizontal
        accessories.spacing = 4
        accessories.alignment = .top
        accessories.setContentHuggingPriority(.required, for: .horizontal)
        accessories.setContentCompressionResistancePriority(.required, for: .horizontal)
        accessories.addArrangedSubview(closeButton)

        header.axis = .horizontal
        header.spacing = 12
        header.alignment = .top
        header.addArrangedSubview(accessories)

        body.axis = .vertical
        body.spacing = 18
        body.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(body)

        scrollView.alwaysBounceVertical = false

        footer.axis = .vertical
        footer.spacing = 16
        footer.isHidden = true
        footer.isLayoutMarginsRelativeArrangement = true
        footer.insetsLayoutMarginsFromSafeArea = false
        footer.layoutMargins = UIEdgeInsets(top: 0,
                                            left: CardSheetViewController.discInset,
                                            bottom: 0,
                                            right: CardSheetViewController.discInset)

        sheet.axis = .vertical
        sheet.spacing = 22
        sheet.translatesAutoresizingMaskIntoConstraints = false
        sheet.addArrangedSubview(header)
        sheet.addArrangedSubview(scrollView)
        sheet.addArrangedSubview(footer)
        card.addSubview(sheet)

        let fit = scrollView.heightAnchor.constraint(equalTo: body.heightAnchor)
        fit.priority = UILayoutPriority(500)
        fitBodyHeight = fit

        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: scrollView.topAnchor),
            body.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor,
                                          constant: CardSheetViewController.discInset),
            body.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor,
                                           constant: -CardSheetViewController.discInset),
            body.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            body.widthAnchor.constraint(equalTo: scrollView.widthAnchor,
                                        constant: -2 * CardSheetViewController.discInset),
            fit,

            sheet.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                                          constant: -CardSheetViewController.margin)
        ])
    }

    private func buildModeConstraints() {
        let overhang = CardSheetViewController.overhang
        let inset = CardSheetViewController.sheetInset

        bottomSheetConstraints = [
            card.topAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor,
                                      constant: CardSheetViewController.topGap),
            sheet.topAnchor.constraint(equalTo: card.topAnchor, constant: inset),
            sheet.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: inset),
            sheet.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -inset)
        ]

        fullSheetConstraints = [
            card.topAnchor.constraint(equalTo: view.topAnchor, constant: -overhang),
            sheet.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor,
                                       constant: inset),
            sheet.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor,
                                           constant: inset),
            sheet.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor,
                                            constant: -inset)
        ]
    }

    private func updateSheetMode() {
        guard isViewLoaded else { return }
        let fullSheet = isFullSheet
        guard fullSheet != appliedFullSheet else { return }
        appliedFullSheet = fullSheet

        NSLayoutConstraint.deactivate(fullSheet ? bottomSheetConstraints : fullSheetConstraints)
        NSLayoutConstraint.activate(fullSheet ? fullSheetConstraints : bottomSheetConstraints)
    }
}

