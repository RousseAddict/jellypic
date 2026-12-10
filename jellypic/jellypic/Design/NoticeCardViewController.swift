import UIKit

struct NoticeAction {
    let title: String
    let perform: () -> Void
}

final class NoticeCardViewController: CardSheetViewController {

    private let titleText: String
    private let message: String
    private let link: NoticeAction?
    private let primary: NoticeAction

    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let linkButton = UIButton(type: .custom)
    private let primaryButton = ActionButton()

    init(title: String, message: String, link: NoticeAction?, primary: NoticeAction) {
        self.titleText = title
        self.message = message
        self.link = link
        self.primary = primary
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildHierarchy()
        applyPalette()
    }

    private func buildHierarchy() {
        titleLabel.font = Typography.title
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.text = titleText
        setHeaderView(titleLabel)

        messageLabel.font = Typography.body
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.numberOfLines = 0
        messageLabel.text = message
        body.addArrangedSubview(messageLabel)

        if let link = link {
            linkButton.titleLabel?.font = UIFontMetrics(forTextStyle: .body)
                .scaledFont(for: .systemFont(ofSize: 16, weight: .semibold))
            linkButton.titleLabel?.adjustsFontForContentSizeCategory = true
            linkButton.contentHorizontalAlignment = .leading
            linkButton.setTitle(link.title + " ›", for: .normal)
            linkButton.accessibilityLabel = link.title
            linkButton.addTarget(self, action: #selector(linkTapped), for: .touchUpInside)
            body.setCustomSpacing(10, after: messageLabel)
            body.addArrangedSubview(linkButton)
        }

        primaryButton.title = primary.title
        primaryButton.addTarget(self, action: #selector(primaryTapped), for: .touchUpInside)
        footer.addArrangedSubview(primaryButton)
        footer.isHidden = false
    }

    @objc private func linkTapped() {
        guard let link = link else { return }
        dismiss(then: link.perform)
    }

    @objc private func primaryTapped() {
        dismiss(then: primary.perform)
    }

    private func dismiss(then action: @escaping () -> Void) {
        guard !isDismissing else { return }
        let dismissed = onDismissed
        onDismissed = {
            dismissed?()
            action()
        }
        dismissCard()
    }

    private func applyPalette() {
        let palette = Theme.palette
        applySheetPalette(palette)
        titleLabel.textColor = palette.textPrimary
        messageLabel.textColor = palette.textSecondary
        linkButton.setTitleColor(palette.textPrimary, for: .normal)
        linkButton.setTitleColor(palette.textPrimary.withAlphaComponent(0.4), for: .highlighted)
        view.applyThemeRecursively(palette)
    }
}
