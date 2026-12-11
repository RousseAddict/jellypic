import SafariServices
import UIKit

final class SettingsViewController: CardSheetViewController {

    private let services: AppServices

    private let identity = UIStackView()

    private let libraryLabel = UILabel()
    private let serverLabel = UILabel()
    private let indexLabel = UILabel()

    private let backupControl = UISegmentedControl()
    private let backupNote = SettingsNoteView()
    private let photoAccessRow = SettingsRowView()
    private let backupModes: [BackupMode] = [.manual, .automatic]

    private lazy var photoAccessGroup = SettingsGroupView(rows: [photoAccessRow], padding: 0)

    private let diskView = ServerDiskView()
    private lazy var diskGroup = SettingsGroupView(rows: [diskView], padding: 0)
    private var adminDisk: ServerDisk?

    private let themeControl = UISegmentedControl()
    private let cacheRow = SettingsRowView()
    private let resyncRow = SettingsRowView()
    private let signOutRow = SettingsRowView()
    private let deletionNote = SettingsNoteView()

    private lazy var deletionGroup = SettingsGroupView(rows: [deletionNote], padding: 0)

    private let setupRow = SettingsRowView()
    private let privacyRow = SettingsRowView()
    private let versionRow = SettingsRowView()
    private static let privacyPolicyAddress = "https://github.com/RousseAddict/jellypic/blob/main/PRIVACY.md"

    private var sectionLabels: [UILabel] = []
    private var themeModes: [ThemeMode] = []

    var onSignedOut: (() -> Void)?
    var onResyncRequested: (() -> Void)?
    var onServerSetupRequested: (() -> Void)?

    init(services: AppServices) {
        self.services = services
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildHierarchy()
        applyPalette()
        render()
        services.upload.refreshAvailability { [weak self] in self?.renderBackup() }
        services.deletion.refreshCapability { [weak self] in self?.renderDeletion() }
        refreshServerDisk()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reloadBackup),
                                               name: LibraryCatchUp.didChangeNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reloadBackup),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(sessionDidExpire),
                                               name: AppServices.sessionExpiredNotification,
                                               object: nil)
    }

    @objc private func sessionDidExpire() {
        guard allowsUserDismissal else { return }
        dismissCard()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func reloadBackup() {
        renderBackup()
    }

    private func buildHierarchy() {
        buildIdentity()
        buildBackupControl()
        buildThemeControl()

        backupNote.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openServerSetup)))

        photoAccessRow.title = "Allow access to all photos"
        photoAccessRow.addTarget(self, action: #selector(openPhotoSettings), for: .touchUpInside)

        cacheRow.title = "Image cache"
        cacheRow.addTarget(self, action: #selector(resetCache), for: .touchUpInside)

        resyncRow.title = "Resync library"
        resyncRow.addTarget(self, action: #selector(confirmResync), for: .touchUpInside)

        signOutRow.title = "Sign out"
        signOutRow.isDestructive = true
        signOutRow.addTarget(self, action: #selector(confirmSignOut), for: .touchUpInside)

        setupRow.title = "Review setup"
        setupRow.addTarget(self, action: #selector(openServerSetup), for: .touchUpInside)

        privacyRow.title = "Privacy policy"
        privacyRow.addTarget(self, action: #selector(openPrivacyPolicy), for: .touchUpInside)

        versionRow.title = "Version"
        versionRow.detail = SettingsViewController.versionText()
        versionRow.isUserInteractionEnabled = false

        body.addArrangedSubview(section("Backup",
                                        [SettingsGroupView(rows: [backupControl, backupNote], padding: 8),
                                         photoAccessGroup,
                                         diskGroup]))
        body.addArrangedSubview(section("Appearance",
                                        [SettingsGroupView(rows: [themeControl], padding: 8)]))
        body.addArrangedSubview(section("Storage",
                                        [SettingsGroupView(rows: [cacheRow, resyncRow], padding: 0)]))
        body.addArrangedSubview(section("Account",
                                        [SettingsGroupView(rows: [signOutRow], padding: 0),
                                         deletionGroup]))
        body.addArrangedSubview(section("About",
                                        [SettingsGroupView(rows: [setupRow, privacyRow, versionRow], padding: 0)]))
    }

    private static func versionText() -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        guard let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else {
            return version
        }
        return "\(version) (\(build))"
    }

    private func buildIdentity() {
        libraryLabel.font = Typography.title
        libraryLabel.adjustsFontForContentSizeCategory = true
        libraryLabel.numberOfLines = 0

        for label in [serverLabel, indexLabel] {
            label.font = Typography.caption
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }

        for label in [libraryLabel, serverLabel, indexLabel] {
            identity.addArrangedSubview(label)
        }
        identity.axis = .vertical
        identity.spacing = 3
        identity.setCustomSpacing(8, after: libraryLabel)
        setHeaderView(identity)
    }

    private func section(_ title: String, _ groups: [SettingsGroupView]) -> UIStackView {
        let header = UILabel()
        header.font = Typography.sectionHeader
        header.adjustsFontForContentSizeCategory = true
        header.attributedText = NSAttributedString(string: title.uppercased(),
                                                   attributes: [.kern: 0.9])
        sectionLabels.append(header)

        let stack = UIStackView(arrangedSubviews: [header] + groups)
        stack.axis = .vertical
        stack.spacing = 8
        return stack
    }

    private func buildBackupControl() {
        for (index, title) in ["Manual", "Automatic"].enumerated() {
            backupControl.insertSegment(withTitle: title, at: index, animated: false)
        }
        backupControl.selectedSegmentIndex = backupModes.firstIndex(of: services.upload.mode) ?? 0
        backupControl.addTarget(self, action: #selector(backupModeChanged), for: .valueChanged)
    }

    private func buildThemeControl() {
        var modes: [ThemeMode] = [.light, .dark]
        var titles = ["Light", "Dark"]

        // LEGACY(ios12): userInterfaceStyle does not exist, so "System" could only ever answer light. Freed at iOS 13.
        if #available(iOS 13.0, *) {
            modes.insert(.system, at: 0)
            titles.insert("System", at: 0)
        }

        themeModes = modes
        for (index, title) in titles.enumerated() {
            themeControl.insertSegment(withTitle: title, at: index, animated: false)
        }
        themeControl.selectedSegmentIndex = themeModes.firstIndex(of: Theme.mode)
            ?? themeModes.firstIndex(of: Theme.isDark ? .dark : .light)
            ?? 0
        themeControl.addTarget(self, action: #selector(themeChanged), for: .valueChanged)
    }

    private func render() {
        libraryLabel.text = Preferences.libraryName ?? "Library"
        serverLabel.text = services.authStore.session?.baseURL.absoluteString
        let total = Preferences.syncTotal
        let indexed = services.store.count()
        indexLabel.text = Preferences.syncCompleted
            ? "\(indexed) photos indexed"
            : "\(indexed) of \(total) photos indexed"
        cacheRow.detail = SettingsViewController.sizeText(services.images.diskUsage())
        renderBackup()
        renderDeletion()
    }

    private func renderDeletion() {
        let text = services.deletion.capability.note(account: services.authStore.session?.username,
                                                     library: Preferences.libraryName)
        deletionNote.text = text
        deletionGroup.isHidden = text == nil
    }

    private func renderBackup() {
        let access = PhotoAccess.current
        if let automatic = backupModes.firstIndex(of: .automatic) {
            backupControl.setEnabled(services.upload.availability.allowsAutomatic && access != .limited,
                                     forSegmentAt: automatic)
        }
        photoAccessGroup.isHidden = access != .limited
        backupNote.text = backupNoteText()

        let needsSetup = services.upload.availability.unavailableReason != nil
        backupNote.action = needsSetup ? "Set up your server ›" : nil
        backupNote.isUserInteractionEnabled = needsSetup
        renderServerDisk()
    }

    private func refreshServerDisk() {
        guard Preferences.isAdministrator == true, let libraryId = Preferences.libraryId else { return }
        services.client.serverStorage { [weak self] result in
            guard let self = self else { return }
            if case .success(let storage) = result, let usage = storage.usage(ofLibrary: libraryId) {
                self.adminDisk = .usage(used: usage.used, total: usage.total)
            }
            self.renderServerDisk()
        }
    }

    private func renderServerDisk() {
        var disk = adminDisk
        if disk == nil, case .ready(let target) = services.upload.availability, let free = target.freeBytes {
            disk = .free(free)
        }
        diskView.disk = disk
        diskGroup.isHidden = disk == nil
    }

    @objc private func openServerSetup() {
        onServerSetupRequested?()
        dismissCard()
    }

    private func backupNoteText() -> String {
        if let reason = services.upload.availability.unavailableReason {
            return reason
        }
        let isLimited = PhotoAccess.current == .limited
        switch services.upload.mode {
        case .manual:
            return isLimited
                ? "Choose photos on the grid to send them\nJellypic only sees the photos you allowed"
                : "Choose photos on the grid to send them"
        case .automatic:
            if isLimited {
                return "Automatic backup needs all photos — a photo taken later never joins a limited selection"
            }
            return "New photos are sent in the background\n" + sweepNoteText() + catchUpNoteText()
        }
    }

    private func catchUpNoteText() -> String {
        let state = services.upload.catchUp
        switch state.phase {
        case .idle, .offered, .declined:
            return ""
        case .running:
            return "\nChecking older photos — \(state.scanned) of \(max(state.total, state.scanned))"
        case .paused:
            guard let text = state.lastErrorText else {
                return "\nOlder photos — \(state.scanned) of \(max(state.total, state.scanned)) checked"
            }
            return "\nOlder photos — " + text
        case .finished:
            return "\nOlder photos checked"
        }
    }

    private func sweepNoteText() -> String {
        guard let at = services.upload.lastSweepAt else {
            return "Waiting for the first background check"
        }
        let result = services.upload.lastSweepResult ?? "checked"
        return "Last checked \(SettingsViewController.sweepFormatter.string(from: at)) — \(result)"
    }

    private static let sweepFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()

    private static func sizeText(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "Empty" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    @objc private func backupModeChanged() {
        let index = backupControl.selectedSegmentIndex
        guard index >= 0, index < backupModes.count else { return }
        services.upload.mode = backupModes[index]
        renderBackup()
        if services.upload.catchUp.phase == .offered {
            offerCatchUp()
        }
    }

    private func offerCatchUp() {
        let alert = UIAlertController(title: "Back up everything?",
                                      message: catchUpOfferText(),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Not now", style: .cancel) { [weak self] _ in
            self?.services.upload.declineCatchUp()
            self?.renderBackup()
        })
        alert.addAction(UIAlertAction(title: "Back up", style: .default) { [weak self] _ in
            self?.startCatchUp()
        })
        present(alert, animated: true, completion: nil)
    }

    private func catchUpOfferText() -> String {
        let total = services.upload.catchUp.total
        let scope = PhotoAccess.current.allowsLibraryRead && total > 0
            ? "the \(total) photos"
            : "the photos"
        return "Jellypic can check \(scope) already on this device and send the ones your server does not have."
    }

    private func startCatchUp() {
        PhotoAccess.request { [weak self] access in
            guard let self = self else { return }
            guard access.allowsLibraryRead else {
                self.report(title: "Not started", message: BackupUploadError.permissionDenied.text)
                return
            }
            self.services.upload.beginCatchUp()
            self.renderBackup()
        }
    }

    @objc private func openPhotoSettings() {
        PhotoAccess.openSystemSettings()
    }

    private func report(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
        present(alert, animated: true, completion: nil)
    }

    @objc private func openPrivacyPolicy() {
        guard let url = URL(string: SettingsViewController.privacyPolicyAddress) else { return }
        present(SFSafariViewController(url: url), animated: true)
    }

    @objc private func themeChanged() {
        let index = themeControl.selectedSegmentIndex
        guard index >= 0, index < themeModes.count else { return }
        Theme.mode = themeModes[index]
        applyPalette()
    }

    @objc private func resetCache() {
        let reclaimed = services.images.diskUsage()
        services.images.clearCaches()
        cacheRow.detail = reclaimed > 0
            ? "Cleared \(SettingsViewController.sizeText(reclaimed))"
            : "Empty"
    }

    @objc private func confirmResync() {
        let known = max(Preferences.syncTotal, services.store.count())
        let scope = known > 0 ? "all \(known) photos" : "the whole library"
        let alert = UIAlertController(title: "Resync the library?",
                                      message: "jellypic empties its index and re-reads \(scope) from the server. That takes a while on this device, and the grid fills back up as they arrive.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "Resync", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.onResyncRequested?()
            self.dismissCard()
        })
        present(alert, animated: true, completion: nil)
    }

    @objc private func confirmSignOut() {
        let indexed = services.store.count()
        let scope = indexed > 0
            ? "The \(indexed) photos indexed on this device are deleted, along with the cached images."
            : "The index and the cached images on this device are deleted."
        let alert = UIAlertController(title: "Sign out?",
                                      message: "\(scope) Nothing on the server changes, and signing back in re-indexes the library from scratch.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "Sign out", style: .destructive) { [weak self] _ in
            self?.signOut()
        })
        present(alert, animated: true, completion: nil)
    }

    private func signOut() {
        signOutRow.isEnabled = false
        signOutRow.detail = "Signing out…"
        allowsUserDismissal = false
        services.signOut { [weak self] serverEndedSession in
            guard let self = self else { return }
            self.onDismissed = self.onSignedOut
            guard serverEndedSession else {
                self.reportSessionLeftOnServer()
                return
            }
            self.dismissCard()
        }
    }

    private func reportSessionLeftOnServer() {
        let alert = UIAlertController(title: "Server not reached",
                                      message: "You are signed out on this iPhone, but the server could not be reached, "
                                          + "so it still accepts this session. To revoke it, an administrator can delete "
                                          + "this iPhone's JellyPic entry in the Jellyfin dashboard, under Devices. "
                                          + "Signing back in to the same account from this iPhone also revokes it.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.dismissCard()
        })
        present(alert, animated: true, completion: nil)
    }

    private func applyPalette() {
        let palette = Theme.palette
        applySheetPalette(palette)
        libraryLabel.textColor = palette.textPrimary
        serverLabel.textColor = palette.textSecondary
        indexLabel.textColor = palette.textSecondary
        for label in sectionLabels {
            label.textColor = palette.textSecondary
        }
        for control in [backupControl, themeControl] {
            control.tintColor = palette.accent
            control.backgroundColor = palette.surface
        }
        view.applyThemeRecursively(palette)
    }
}

final class SettingsGroupView: UIView, Themed {

    private let background = SquircleView()
    private let stack = UIStackView()
    private var separators: [UIView] = []

    init(rows: [UIView], padding: CGFloat) {
        super.init(frame: .zero)
        backgroundColor = .clear

        background.cornerRadius = 16
        background.isUserInteractionEnabled = false
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)

        stack.axis = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        for (index, row) in rows.enumerated() {
            if index > 0 {
                stack.addArrangedSubview(makeSeparator())
            }
            stack.addArrangedSubview(row)
        }

        NSLayoutConstraint.activate([
            background.topAnchor.constraint(equalTo: topAnchor),
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.topAnchor.constraint(equalTo: topAnchor, constant: padding),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding)
        ])

        applyTheme(Theme.palette)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    private func makeSeparator() -> UIView {
        let container = UIView()
        let line = UIView()
        line.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(line)

        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            line.topAnchor.constraint(equalTo: container.topAnchor),
            line.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            line.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])

        separators.append(line)
        return container
    }

    func applyTheme(_ palette: ThemePalette) {
        background.fillColor = palette.field
        for line in separators {
            line.backgroundColor = palette.separator
        }
    }
}

final class SettingsNoteView: UIView, Themed {

    private let label = UILabel()
    private var palette = Theme.palette

    var text: String? {
        didSet { render() }
    }

    var action: String? {
        didSet { render() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        label.font = Typography.caption
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10)
        ])

        applyTheme(Theme.palette)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func applyTheme(_ palette: ThemePalette) {
        self.palette = palette
        render()
    }

    private func render() {
        guard let action = action else {
            label.attributedText = nil
            label.text = text
            label.textColor = palette.textSecondary
            return
        }
        let caption = Typography.caption
        let emphasis = UIFont.systemFont(ofSize: caption.pointSize, weight: .semibold)
        let note = NSMutableAttributedString(string: text.map { $0 + "\n" } ?? "",
                                             attributes: [.font: caption,
                                                          .foregroundColor: palette.textSecondary])
        note.append(NSAttributedString(string: action,
                                       attributes: [.font: emphasis,
                                                    .foregroundColor: palette.textPrimary]))
        label.attributedText = note
    }
}

final class SettingsRowView: UIControl, Themed {

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()

    var title: String = "" {
        didSet { titleLabel.text = title }
    }

    var detail: String? {
        didSet { detailLabel.text = detail }
    }

    var isDestructive = false {
        didSet { applyTheme(Theme.palette) }
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.5 }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        titleLabel.font = Typography.body
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        detailLabel.font = Typography.caption
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textAlignment = .right
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(detailLabel)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            detailLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor,
                                                 constant: 12),
            detailLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            detailLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        applyTheme(Theme.palette)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: CGSize {
        return CGSize(width: UIView.noIntrinsicMetric, height: 48)
    }

    func applyTheme(_ palette: ThemePalette) {
        titleLabel.textColor = isDestructive ? palette.danger : palette.textPrimary
        detailLabel.textColor = palette.textSecondary
    }
}

enum ServerDisk {
    case usage(used: Int64, total: Int64)
    case free(Int64)
}

final class ServerDiskView: UIView, Themed {

    private static let nearlyFullRatio = 0.95
    private static let nearlyFullFreeBytes: Int64 = 2_000_000_000
    private static let barHeight: CGFloat = 4
    private static let warning = "Almost full: backup stops when the disk is full."

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let barHolder = UIView()
    private let track = UIView()
    private let fill = UIView()
    private let noteHolder = UIView()
    private let noteLabel = UILabel()
    private var fillWidth: NSLayoutConstraint?
    private var isNearlyFull = false

    var disk: ServerDisk? {
        didSet { render() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityLabel = "Server disk"

        titleLabel.font = Typography.body
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.text = "Server disk"
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        detailLabel.font = Typography.caption
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textAlignment = .right
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detailLabel.translatesAutoresizingMaskIntoConstraints = false

        let topRow = UIView()
        topRow.addSubview(titleLabel)
        topRow.addSubview(detailLabel)

        track.layer.cornerRadius = ServerDiskView.barHeight / 2
        track.clipsToBounds = true
        track.translatesAutoresizingMaskIntoConstraints = false
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)
        barHolder.addSubview(track)

        noteLabel.font = Typography.caption
        noteLabel.adjustsFontForContentSizeCategory = true
        noteLabel.numberOfLines = 0
        noteLabel.text = ServerDiskView.warning
        noteLabel.translatesAutoresizingMaskIntoConstraints = false
        noteHolder.addSubview(noteLabel)

        let stack = UIStackView(arrangedSubviews: [topRow, barHolder, noteHolder])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),

            topRow.heightAnchor.constraint(equalToConstant: 48),
            titleLabel.leadingAnchor.constraint(equalTo: topRow.leadingAnchor, constant: 16),
            titleLabel.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),
            detailLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 12),
            detailLabel.trailingAnchor.constraint(equalTo: topRow.trailingAnchor, constant: -16),
            detailLabel.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),

            track.topAnchor.constraint(equalTo: barHolder.topAnchor),
            track.leadingAnchor.constraint(equalTo: barHolder.leadingAnchor, constant: 16),
            track.trailingAnchor.constraint(equalTo: barHolder.trailingAnchor, constant: -16),
            track.heightAnchor.constraint(equalToConstant: ServerDiskView.barHeight),
            track.bottomAnchor.constraint(equalTo: barHolder.bottomAnchor, constant: -12),

            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),

            noteLabel.topAnchor.constraint(equalTo: noteHolder.topAnchor),
            noteLabel.leadingAnchor.constraint(equalTo: noteHolder.leadingAnchor, constant: 16),
            noteLabel.trailingAnchor.constraint(equalTo: noteHolder.trailingAnchor, constant: -16),
            noteLabel.bottomAnchor.constraint(equalTo: noteHolder.bottomAnchor, constant: -12)
        ])

        render()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func applyTheme(_ palette: ThemePalette) {
        titleLabel.textColor = palette.textPrimary
        detailLabel.textColor = isNearlyFull && barHolder.isHidden ? palette.danger : palette.textSecondary
        track.backgroundColor = palette.separator
        fill.backgroundColor = isNearlyFull ? palette.danger : palette.textPrimary
        noteLabel.textColor = palette.textSecondary
    }

    private func render() {
        var fraction: CGFloat = 0
        switch disk {
        case .usage(let used, let total)?:
            let ratio = total > 0 ? Double(used) / Double(total) : 0
            fraction = CGFloat(min(max(ratio, 0), 1))
            isNearlyFull = ratio >= ServerDiskView.nearlyFullRatio
            detailLabel.text = ServerDiskView.usageText(used: used, total: total)
            accessibilityValue = "\(ServerDiskView.bytes(used)) of \(ServerDiskView.bytes(total)) used"
            barHolder.isHidden = false
        case .free(let free)?:
            isNearlyFull = free < ServerDiskView.nearlyFullFreeBytes
            detailLabel.text = "\(ServerDiskView.bytes(free)) free"
            accessibilityValue = detailLabel.text
            barHolder.isHidden = true
        case nil:
            isNearlyFull = false
            detailLabel.text = nil
            accessibilityValue = nil
            barHolder.isHidden = true
        }
        noteHolder.isHidden = !isNearlyFull
        if isNearlyFull, let value = accessibilityValue {
            accessibilityValue = value + ". " + ServerDiskView.warning
        }

        fillWidth?.isActive = false
        fillWidth = fill.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: fraction)
        fillWidth?.isActive = true
        applyTheme(Theme.palette)
    }

    private static func bytes(_ count: Int64) -> String {
        return ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    private static func usageText(used: Int64, total: Int64) -> String {
        let usedText = bytes(used)
        let totalText = bytes(total)
        let usedParts = usedText.components(separatedBy: .whitespaces)
        let totalParts = totalText.components(separatedBy: .whitespaces)
        if usedParts.count == 2, totalParts.count == 2, usedParts[1] == totalParts[1] {
            return "\(usedParts[0]) of \(totalText)"
        }
        return "\(usedText) of \(totalText)"
    }
}
