import UIKit

final class CalloutViewController: UIViewController {

    private static let maximumWidth: CGFloat = 260
    private static let screenMargin: CGFloat = 16
    private static let padding: CGFloat = 14
    private static let lifetime: TimeInterval = 6

    private let message: String
    private let actionTitle: String
    private let action: () -> Void

    private let messageLabel = UILabel()
    private let actionButton = UIButton(type: .custom)
    private var expiry: DispatchWorkItem?

    init(message: String, actionTitle: String, action: @escaping () -> Void) {
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .popover
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func present(pointingAt source: UIView, from host: UIViewController) {
        loadViewIfNeeded()
        guard let popover = popoverPresentationController else { return }
        popover.sourceView = source
        popover.sourceRect = source.bounds
        popover.permittedArrowDirections = .up
        popover.backgroundColor = Theme.palette.surface
        popover.delegate = self
        preferredContentSize = fittingSize(in: host.view.bounds.width)
        host.present(self, animated: true, completion: nil)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.palette
        view.backgroundColor = palette.surface

        let font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15))
        messageLabel.font = font
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.numberOfLines = 0
        messageLabel.textColor = palette.textSecondary
        messageLabel.text = message

        let emphasis = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15, weight: .semibold))
        actionButton.titleLabel?.font = emphasis
        actionButton.titleLabel?.adjustsFontForContentSizeCategory = true
        actionButton.contentHorizontalAlignment = .leading
        actionButton.setTitle(actionTitle + " ›", for: .normal)
        actionButton.setTitleColor(palette.textPrimary, for: .normal)
        actionButton.setTitleColor(palette.textPrimary.withAlphaComponent(0.4), for: .highlighted)
        actionButton.accessibilityLabel = actionTitle
        actionButton.addTarget(self, action: #selector(performAction), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [messageLabel, actionButton])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let padding = CalloutViewController.padding
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: padding - 2),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -(padding - 6)),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: padding),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -padding)
        ])

        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(performAction)))
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIAccessibility.post(notification: .layoutChanged, argument: messageLabel)
        guard !UIAccessibility.isVoiceOverRunning else { return }
        let expiry = DispatchWorkItem { [weak self] in
            self?.dismiss(animated: true, completion: nil)
        }
        self.expiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + CalloutViewController.lifetime, execute: expiry)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        expiry?.cancel()
        expiry = nil
    }

    private func fittingSize(in hostWidth: CGFloat) -> CGSize {
        let width = min(CalloutViewController.maximumWidth, hostWidth - CalloutViewController.screenMargin * 2)
        let padding = CalloutViewController.padding
        let textWidth = width - padding * 2
        let messageHeight = messageLabel.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude)).height
        let actionHeight = actionButton.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude)).height
        let height = (padding - 2) + messageHeight + 4 + actionHeight + (padding - 6)
        return CGSize(width: width, height: ceil(height))
    }

    @objc private func performAction() {
        expiry?.cancel()
        let action = self.action
        dismiss(animated: true, completion: action)
    }
}

extension CalloutViewController: UIPopoverPresentationControllerDelegate {

    func adaptivePresentationStyle(for controller: UIPresentationController) -> UIModalPresentationStyle {
        return .none
    }

    func adaptivePresentationStyle(for controller: UIPresentationController,
                                   traitCollection: UITraitCollection) -> UIModalPresentationStyle {
        return .none
    }
}
