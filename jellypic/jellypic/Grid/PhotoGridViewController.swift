import UIKit

final class PhotoGridViewController: UIViewController {

    private static let chromeInset: CGFloat = 56
    private static let scrubberInset: CGFloat = 72
    private static let brandFadeDistance: CGFloat = 40
    private static let brandMarkSide: CGFloat = 22
    private static let refreshLookback: TimeInterval = 48 * 60 * 60
    private static let arrivalCheckDelays: [TimeInterval] = [70, 60]

    private let services: AppServices

    private let layout = UICollectionViewFlowLayout()
    private var collectionView: UICollectionView!
    private let settingsButton = FloatingButton(glyph: PersonGlyphView(), label: "Settings")
    private let mapButton = FloatingButton(glyph: MapGlyphView(), label: "Map")
    private let banner = SyncBannerView()
    private let refreshControl = UIRefreshControl()
    private let brand = UIStackView()
    private let brandLabel = UILabel()
    private let emptyLabel = UILabel()
    private let scrubber = MonthScrubberView()
    private let sendButton = FloatingButton(glyph: PlusGlyphView(), label: "Send photos")

    private var timeline: PhotoTimeline!
    private var pendingReload = false
    private var thumbnailPixels = 0
    private var horizontalInset: CGFloat = 0
    private var transitionIndexPath: IndexPath?
    private weak var hiddenCell: PhotoCell?
    private weak var viewer: PhotoViewerViewController?
    private var isBannerVisible = false
    private var isSessionExpired = false
    private var isQueueBannerVisible = false
    private var syncError: JellyfinError?
    private var didIntroduceScrubber = false
    private var didOfferOnboarding = false
    private var opensServerSetupAfterSettings = false
    private var sentSeen = 0
    private var arrivingCount = 0
    private var arrivalBaseline: Int?
    private var arrivalAttempt = 0
    private var arrivalToken = 0
    private var arrivalCheck: DispatchWorkItem?

    var onSignedOut: (() -> Void)?

    init(services: AppServices) {
        self.services = services
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildHierarchy()
        buildTimeline()
        wireScrubber()
        sentSeen = services.upload.queueState.sent

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(themeDidChange),
                                               name: Theme.didChangeNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(sessionDidExpire),
                                               name: AppServices.sessionExpiredNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(catchUp),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(refreshSendButton),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(updateQueueBanner),
                                               name: UploadQueue.didChangeNotification,
                                               object: nil)

        applyPalette()
        refreshEmptyState()

        if services.isSessionExpired {
            sessionDidExpire()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        startSync()
        catchUp()
        refreshSendButton()
        updateQueueBanner()
        introduceScrubber()
        offerOnboardingIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateItemSize()
    }

    private func buildHierarchy() {
        layout.minimumInteritemSpacing = GridMetrics.spacing
        layout.minimumLineSpacing = GridMetrics.spacing
        layout.sectionInset = UIEdgeInsets(top: 0, left: 0, bottom: 16, right: 0)

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.alwaysBounceVertical = true
        collectionView.showsVerticalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(PhotoCell.self, forCellWithReuseIdentifier: PhotoCell.reuseIdentifier)
        collectionView.register(MonthHeaderView.self,
                                forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                                withReuseIdentifier: MonthHeaderView.reuseIdentifier)
        collectionView.contentInset = UIEdgeInsets(top: PhotoGridViewController.chromeInset,
                                                   left: 0,
                                                   bottom: 0,
                                                   right: 0)
        refreshControl.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        collectionView.refreshControl = refreshControl
        view.addSubview(collectionView)

        emptyLabel.font = Typography.body
        emptyLabel.adjustsFontForContentSizeCategory = true
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.text = "No photos in this library yet."
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)

        let mark = UIImageView(image: UIImage(named: "LogoMark"))
        mark.contentMode = .scaleAspectFit
        mark.translatesAutoresizingMaskIntoConstraints = false

        brandLabel.font = Typography.headline
        brandLabel.adjustsFontForContentSizeCategory = true
        brandLabel.text = "Jellypic"

        brand.axis = .horizontal
        brand.alignment = .center
        brand.spacing = 8
        brand.isUserInteractionEnabled = false
        brand.translatesAutoresizingMaskIntoConstraints = false
        brand.addArrangedSubview(mark)
        brand.addArrangedSubview(brandLabel)
        view.addSubview(brand)

        banner.alpha = 0
        banner.onTap = { [weak self] in self?.bannerTapped() }
        banner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(banner)

        scrubber.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrubber)

        settingsButton.touchInsets = UIEdgeInsets(top: -4, left: 0, bottom: -4, right: -4)
        settingsButton.addTarget(self, action: #selector(showSettings), for: .touchUpInside)
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(settingsButton)

        mapButton.touchInsets = UIEdgeInsets(top: -4, left: 0, bottom: -4, right: 0)
        mapButton.addTarget(self, action: #selector(showMap), for: .touchUpInside)
        mapButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mapButton)

        sendButton.isDimmed = true
        sendButton.touchInsets = UIEdgeInsets(top: -4, left: 0, bottom: -4, right: 0)
        sendButton.addTarget(self, action: #selector(showPicker), for: .touchUpInside)
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(sendButton)

        NSLayoutConstraint.activate([
            sendButton.centerYAnchor.constraint(equalTo: settingsButton.centerYAnchor),
            sendButton.trailingAnchor.constraint(equalTo: mapButton.leadingAnchor),

            scrubber.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor,
                                          constant: PhotoGridViewController.scrubberInset),
            scrubber.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                                             constant: -16),
            scrubber.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrubber.widthAnchor.constraint(equalToConstant: MonthScrubberView.width),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),

            settingsButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            settingsButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor,
                                                     constant: -4),

            mapButton.centerYAnchor.constraint(equalTo: settingsButton.centerYAnchor),
            mapButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor),

            mark.widthAnchor.constraint(equalToConstant: PhotoGridViewController.brandMarkSide),
            mark.heightAnchor.constraint(equalToConstant: PhotoGridViewController.brandMarkSide),

            brand.centerYAnchor.constraint(equalTo: settingsButton.centerYAnchor),
            brand.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor,
                                           constant: 16),
            brand.trailingAnchor.constraint(lessThanOrEqualTo: sendButton.leadingAnchor,
                                            constant: -24),

            banner.centerYAnchor.constraint(equalTo: settingsButton.centerYAnchor),
            banner.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor,
                                            constant: 12),
            banner.trailingAnchor.constraint(lessThanOrEqualTo: sendButton.leadingAnchor, constant: -24)
        ])
    }

    private func buildTimeline() {
        timeline = services.store.makeTimeline()
        timeline.onChange = { [weak self] in
            guard let self = self else { return }
            self.pendingReload = true
            self.applyReloadIfIdle()
            self.viewer?.timelineDidChange()
        }
        timeline.onReset = { [weak self] in
            guard let self = self else { return }
            self.pendingReload = false
            self.collectionView.reloadData()
            self.refreshEmptyState()
            self.viewer?.timelineDidChange()
        }
    }

    private func wireScrubber() {
        scrubber.onScrub = { [weak self] progress in
            self?.scrubTo(progress)
        }
        scrubber.onScrubbingChanged = { [weak self] isScrubbing in
            guard let self = self else { return }
            self.services.images.isSuspended = isScrubbing
            if !isScrubbing {
                self.reloadVisibleThumbnails()
            }
        }
    }

    private func introduceScrubber() {
        guard !didIntroduceScrubber, scrollableHeight() != nil else { return }
        didIntroduceScrubber = true
        scrubber.reveal()
        scrubber.scheduleFade()
    }

    private func scrubTo(_ progress: CGFloat) {
        guard let travel = scrollableHeight() else { return }
        let y = -collectionView.adjustedContentInset.top + travel * progress
        collectionView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        scrubber.setTitle(topVisibleMonthTitle())
    }

    private func scrollableHeight() -> CGFloat? {
        let travel = collectionView.contentSize.height
            - collectionView.bounds.height
            + collectionView.adjustedContentInset.top
            + collectionView.adjustedContentInset.bottom
        return travel > 0 ? travel : nil
    }

    private func scrubberProgress() -> CGFloat {
        guard let travel = scrollableHeight() else { return 0 }
        let offset = collectionView.contentOffset.y + collectionView.adjustedContentInset.top
        return min(max(offset / travel, 0), 1)
    }

    private func topVisibleMonthTitle() -> String? {
        guard let section = collectionView.indexPathsForVisibleItems.map({ $0.section }).min() else {
            return nil
        }
        return MonthKey.shortTitle(for: timeline.monthKey(forSection: section))
    }

    private func reloadVisibleThumbnails() {
        guard !pendingReload else {
            applyReload()
            return
        }
        let visible = collectionView.indexPathsForVisibleItems
        guard !visible.isEmpty else { return }
        UIView.performWithoutAnimation {
            collectionView.reloadItems(at: visible)
        }
    }

    private func updateItemSize() {
        let inset = max(view.safeAreaInsets.left, view.safeAreaInsets.right)
        let width = collectionView.bounds.width - inset * 2
        guard width > 0 else { return }

        let side = GridMetrics.itemSide(forWidth: width)
        guard side > 0 else { return }

        let pixels = GridMetrics.thumbnailPixels(for: side)
        guard layout.itemSize.width != side || thumbnailPixels != pixels else { return }

        horizontalInset = inset
        layout.itemSize = CGSize(width: side, height: side)
        layout.sectionInset = UIEdgeInsets(top: 0, left: inset, bottom: 16, right: inset)
        layout.headerReferenceSize = CGSize(width: collectionView.bounds.width,
                                            height: MonthHeaderView.height)
        layout.invalidateLayout()

        guard thumbnailPixels != pixels else { return }
        thumbnailPixels = pixels
        collectionView.reloadData()
    }

    private func startSync() {
        guard let libraryId = Preferences.libraryId else { return }
        services.sync.onProgress = { [weak self] progress in
            self?.showBanner("Indexing \(progress.indexed) of \(progress.total)")
        }
        services.sync.onFinish = { [weak self] error in
            guard let self = self else { return }
            self.syncError = error
            if error != nil {
                self.showBanner("Can't update · Details", accessory: .alert)
            } else {
                self.hideBanner()
            }
            self.refreshEmptyState()
        }
        guard !services.sync.isRunning else { return }
        syncError = nil
        services.sync.start(libraryId: libraryId)
        if services.sync.isRunning {
            showBanner("Indexing…")
        }
    }

    @objc private func catchUp() {
        guard let libraryId = Preferences.libraryId else { return }
        services.sync.catchUp(libraryId: libraryId) { [weak self] in
            self?.resolveArrival()
        }
    }

    @objc private func pullToRefresh() {
        guard let libraryId = Preferences.libraryId else {
            refreshControl.endRefreshing()
            return
        }
        services.sync.catchUp(libraryId: libraryId,
                              lookback: PhotoGridViewController.refreshLookback) { [weak self] in
            self?.refreshControl.endRefreshing()
            self?.resolveArrival()
        }
    }

    private func noteSent(_ sent: Int) {
        if sent < sentSeen {
            sentSeen = sent
        }
        guard sent > sentSeen else { return }
        arrivingCount += sent - sentSeen
        sentSeen = sent
        arrivalBaseline = services.store.count()
        arrivalToken += 1
        scheduleArrivalCheck(attempt: 0)
    }

    private func scheduleArrivalCheck(attempt: Int) {
        arrivalCheck?.cancel()
        guard attempt < PhotoGridViewController.arrivalCheckDelays.count else {
            endArrival()
            return
        }
        arrivalAttempt = attempt
        let check = DispatchWorkItem { [weak self] in
            self?.checkArrival()
        }
        arrivalCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + PhotoGridViewController.arrivalCheckDelays[attempt],
                                      execute: check)
    }

    private func checkArrival() {
        arrivalCheck = nil
        guard let libraryId = Preferences.libraryId else {
            endArrival()
            return
        }
        let token = arrivalToken
        services.sync.catchUp(libraryId: libraryId) { [weak self] in
            guard let self = self, token == self.arrivalToken, self.arrivalBaseline != nil else { return }
            guard !self.resolveArrival() else { return }
            self.scheduleArrivalCheck(attempt: self.arrivalAttempt + 1)
        }
    }

    @discardableResult
    private func resolveArrival() -> Bool {
        guard let baseline = arrivalBaseline, services.store.count() > baseline else { return false }
        endArrival()
        return true
    }

    private func endArrival() {
        arrivalCheck?.cancel()
        arrivalCheck = nil
        arrivalBaseline = nil
        arrivingCount = 0
        updateQueueBanner()
    }

    private func bannerTapped() {
        if isSessionExpired {
            presentReauth()
            return
        }
        if isQueueBannerVisible {
            let state = services.upload.queueState
            if state.pending == 0, state.failed == 0, arrivingCount > 0 {
                arrivingCount = 0
                updateQueueBanner()
                return
            }
            if state.isRunning {
                services.upload.stopQueue()
            } else if state.pending > 0 {
                if let reason = state.stopReason, reason.needsAttention {
                    presentStoppedNotice(reason, waiting: state.pending)
                } else {
                    services.upload.resumeQueue()
                }
            } else {
                presentFailedNotice(state)
            }
            return
        }
        if let error = syncError {
            presentSyncNotice(error)
        }
    }

    private func presentStoppedNotice(_ reason: BackupUploadError, waiting: Int) {
        let waitingText = waiting == 1 ? "1 photo is waiting." : "\(waiting) photos are waiting."
        let link = reason.needsServerSetup
            ? NoticeAction(title: "How to fix") { [weak self] in self?.presentOnboarding(startsAtServer: true) }
            : nil
        presentNotice(title: "Backup stopped",
                      message: reason.text + " " + waitingText,
                      link: link,
                      primary: stoppedAction(for: reason))
    }

    private func stoppedAction(for reason: BackupUploadError) -> NoticeAction {
        switch reason {
        case .permissionDenied:
            return NoticeAction(title: "Open Settings") { PhotoAccess.openSystemSettings() }
        case .unauthorized:
            return NoticeAction(title: "Sign in") { [weak self] in
                guard let self = self else { return }
                if self.isSessionExpired {
                    self.presentReauth()
                } else {
                    self.services.upload.resumeQueue()
                }
            }
        case .notReady, .photoUnavailable, .waitingForWiFi, .refused, .stopped:
            return NoticeAction(title: "Retry") { [weak self] in self?.services.upload.resumeQueue() }
        }
    }

    private func presentFailedNotice(_ state: UploadQueueState) {
        let single = state.failed == 1
        let title = single ? "1 photo not sent" : "\(state.failed) photos not sent"
        let advice = single
            ? "It is still on this iPhone: pick it again with + to retry."
            : "They are still on this iPhone: pick them again with + to retry."
        let reasons = PhotoGridViewController.failureLines(state.failures, total: state.failed)
        presentNotice(title: title,
                      message: reasons.isEmpty ? advice : reasons + "\n\n" + advice,
                      link: nil,
                      primary: NoticeAction(title: "OK") { [weak self] in self?.services.upload.clearQueue() })
    }

    private static func failureLines(_ failures: [String: Int], total: Int) -> String {
        if failures.count == 1, let only = failures.first, only.value == total {
            return only.key
        }
        return failures
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { "\($0.value) · \($0.key)" }
            .joined(separator: "\n")
    }

    private func presentSyncNotice(_ error: JellyfinError) {
        presentNotice(title: "Library not updated",
                      message: error.localizedDescription,
                      link: nil,
                      primary: NoticeAction(title: "Retry") { [weak self] in self?.startSync() })
    }

    private func presentNotice(title: String, message: String, link: NoticeAction?, primary: NoticeAction) {
        guard view.window != nil,
              presentedViewController == nil,
              !children.contains(where: { $0 is CardSheetViewController }) else { return }
        let notice = NoticeCardViewController(title: title, message: message, link: link, primary: primary)
        notice.present(over: self)
    }

    @objc private func updateQueueBanner() {
        let state = services.upload.queueState
        noteSent(state.sent)
        let done = state.sent + state.duplicates + state.failed

        if state.pending > 0 {
            if state.isRunning {
                showQueueBanner("Sending \(done + state.inFlight) of \(done + state.pending) — tap to stop")
            } else if let reason = state.stopReason, reason.needsAttention {
                showQueueBanner("Backup stopped · Details", accessory: .alert)
            } else if state.stopReason != nil {
                showQueueBanner("Waiting for Wi-Fi — tap to retry", accessory: .none)
            } else {
                showQueueBanner("Paused — tap to resume", accessory: .none)
            }
            return
        }

        if state.failed > 0 {
            showQueueBanner("\(state.failed) not sent · Details", accessory: .alert)
            return
        }

        if arrivingCount > 0 {
            showQueueBanner("\(arrivingCount) sent — appearing in about a minute")
            return
        }

        hideQueueBanner()
    }

    private func showQueueBanner(_ text: String, accessory: SyncBannerView.Accessory = .spinner) {
        isQueueBannerVisible = true
        guard !isSessionExpired else { return }
        banner.accessory = accessory
        banner.text = text
        revealBanner()
    }

    private func hideQueueBanner() {
        guard isQueueBannerVisible else { return }
        isQueueBannerVisible = false
        if services.sync.isSyncing {
            showBanner("Indexing…")
        } else {
            hideBanner()
        }
    }

    private func showBanner(_ text: String, accessory: SyncBannerView.Accessory = .spinner) {
        guard !isSessionExpired, !isQueueBannerVisible else { return }
        banner.accessory = accessory
        banner.text = text
        revealBanner()
    }

    private func revealBanner() {
        guard !isBannerVisible else { return }
        isBannerVisible = true
        UIView.animate(withDuration: 0.24) {
            self.banner.alpha = 1
            self.brand.alpha = self.brandAlpha()
        }
    }

    private func hideBanner() {
        guard isBannerVisible, !isSessionExpired, !isQueueBannerVisible else { return }
        isBannerVisible = false
        UIView.animate(withDuration: 0.24) {
            self.banner.alpha = 0
            self.brand.alpha = self.brandAlpha()
        }
    }

    private func headerAlpha() -> CGFloat {
        let scrolled = collectionView.contentOffset.y + collectionView.adjustedContentInset.top
        let progress = scrolled / PhotoGridViewController.brandFadeDistance
        return 1 - min(max(progress, 0), 1)
    }

    private func brandAlpha() -> CGFloat {
        return isBannerVisible ? 0 : headerAlpha()
    }

    private func updateHeaderAlpha() {
        brand.alpha = brandAlpha()
    }

    private func refreshEmptyState() {
        emptyLabel.isHidden = !timeline.isEmpty || !Preferences.syncCompleted
    }

    private func applyReloadIfIdle() {
        guard pendingReload,
              !collectionView.isDragging,
              !collectionView.isDecelerating else { return }
        applyReload()
    }

    private func applyReload() {
        pendingReload = false
        collectionView.reloadData()
        refreshEmptyState()
    }

    @objc private func sessionDidExpire() {
        isSessionExpired = true
        banner.accessory = .none
        banner.text = "Session expired — tap to sign in"
        revealBanner()
    }

    private func presentReauth() {
        guard isSessionExpired, let session = services.authStore.session else { return }
        let reauth = ReauthViewController(services: services, session: session)
        reauth.onSignedIn = { [weak self] in self?.sessionDidResume() }
        reauth.present(over: self)
    }

    private func sessionDidResume() {
        isSessionExpired = false
        hideBanner()
        reloadVisibleThumbnails()
        startSync()
        services.upload.resumeQueue()
        updateQueueBanner()
    }

    @objc private func showSettings() {
        let settings = SettingsViewController(services: services)
        settings.onSignedOut = { [weak self] in self?.onSignedOut?() }
        settings.onResyncRequested = { [weak self] in self?.restartSync() }
        settings.onServerSetupRequested = { [weak self] in self?.opensServerSetupAfterSettings = true }
        settings.onDismissed = { [weak self] in
            guard let self = self else { return }
            self.catchUp()
            self.refreshSendButton()
            guard self.opensServerSetupAfterSettings else { return }
            self.opensServerSetupAfterSettings = false
            self.presentOnboarding(startsAtServer: true)
        }
        settings.present(over: self)
    }

    private func offerOnboardingIfNeeded() {
        guard !didOfferOnboarding, !isSessionExpired, services.upload.needsOnboarding else { return }
        didOfferOnboarding = true
        presentOnboarding(startsAtServer: false)
    }

    private func presentOnboarding(startsAtServer: Bool) {
        OnboardingViewController.prepare(services) { [weak self] in
            guard let self = self,
                  !self.isSessionExpired,
                  self.view.window != nil,
                  !self.children.contains(where: { $0 is CardSheetViewController }) else { return }
            let onboarding = OnboardingViewController(services: self.services, startsAtServer: startsAtServer)
            onboarding.onDismissed = { [weak self] in
                self?.services.upload.markOnboardingSeen()
                self?.refreshSendButton()
            }
            onboarding.present(over: self)
        }
    }

    @objc private func refreshSendButton() {
        services.upload.refreshAvailability { [weak self] in
            self?.updateSendButton()
        }
    }

    private func updateSendButton() {
        sendButton.isDimmed = services.upload.sendBlocker != nil
        guard case .ready = services.upload.availability else { return }

        if services.upload.queueState.canAutoResume {
            services.upload.resumeQueue()
        }
    }

    @objc private func showPicker() {
        if let blocker = services.upload.sendBlocker {
            explain(blocker)
            return
        }
        present(AssetPickerViewController(services: services), animated: true, completion: nil)
    }

    private func explain(_ blocker: SendBlocker) {
        guard presentedViewController == nil, view.window != nil else { return }
        let callout = CalloutViewController(message: blocker.message, actionTitle: blocker.actionTitle) { [weak self] in
            self?.resolve(blocker)
        }
        callout.present(pointingAt: sendButton, from: self)
    }

    private func resolve(_ blocker: SendBlocker) {
        switch blocker {
        case .server:
            presentOnboarding(startsAtServer: true)
        case .serverUnchecked:
            services.upload.refreshAvailability { [weak self] in
                guard let self = self else { return }
                self.updateSendButton()
                if let blocker = self.services.upload.sendBlocker {
                    self.explain(blocker)
                }
            }
        case .photoAccess:
            PhotoAccess.openSystemSettings()
        }
    }

    @objc private func showMap() {
        presentMap(latitude: nil, longitude: nil)
    }

    private func presentMap(latitude: Double?, longitude: Double?) {
        let map = MapViewController(services: services)
        if let latitude = latitude, let longitude = longitude {
            map.focus(latitude: latitude, longitude: longitude)
        }
        present(map, animated: true, completion: nil)
    }

    private func restartSync() {
        guard let libraryId = Preferences.libraryId else { return }
        syncError = nil
        services.sync.refresh(libraryId: libraryId)
        if services.sync.isSyncing {
            showBanner("Indexing…")
        }
    }

    @objc private func themeDidChange() {
        applyPalette()
        collectionView.reloadData()
    }

    private func applyPalette() {
        let palette = Theme.palette
        view.backgroundColor = palette.background
        collectionView.backgroundColor = palette.background
        emptyLabel.textColor = palette.textSecondary
        brandLabel.textColor = palette.textPrimary
        refreshControl.tintColor = palette.textSecondary
        view.applyThemeRecursively(palette)
    }
}

extension PhotoGridViewController: UICollectionViewDataSource {

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        return timeline.sectionCount
    }

    func collectionView(_ collectionView: UICollectionView,
                        numberOfItemsInSection section: Int) -> Int {
        return timeline.numberOfPhotos(inSection: section)
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PhotoCell.reuseIdentifier,
                                                      for: indexPath) as! PhotoCell
        guard let photo = timeline.photoIfPresent(at: indexPath) else {
            cell.configureEmpty(palette: Theme.palette)
            return cell
        }
        cell.configure(itemId: photo.id,
                       tag: photo.imageTag,
                       pixels: thumbnailPixels,
                       duration: photo.isVideo ? photo.duration : nil,
                       palette: Theme.palette,
                       loader: services.images)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind,
                                                                     withReuseIdentifier: MonthHeaderView.reuseIdentifier,
                                                                     for: indexPath) as! MonthHeaderView
        header.configure(monthKey: timeline.monthKey(forSection: indexPath.section),
                         palette: Theme.palette,
                         leadingInset: horizontalInset)
        return header
    }
}

extension PhotoGridViewController: UICollectionViewDelegate {

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        transitionIndexPath = indexPath

        let viewer = PhotoViewerViewController(services: services,
                                               timeline: timeline,
                                               startAt: indexPath,
                                               thumbnailPixels: thumbnailPixels)
        viewer.transitionSource = self
        viewer.allowsDeletion = true
        viewer.onWillDismiss = { [weak self] path in
            self?.prepareForReturn(to: path)
        }
        viewer.onSignInRequested = { [weak self] in
            guard let self = self else { return }
            self.dismiss(animated: true) {
                self.presentReauth()
            }
        }
        viewer.onShowLocation = { [weak self] latitude, longitude in
            guard let self = self else { return }
            self.dismiss(animated: true) {
                self.presentMap(latitude: latitude, longitude: longitude)
            }
        }
        self.viewer = viewer
        present(viewer, animated: true, completion: nil)
    }

    private func prepareForReturn(to indexPath: IndexPath) {
        transitionIndexPath = indexPath
        guard indexPath.section < collectionView.numberOfSections,
              indexPath.item < collectionView.numberOfItems(inSection: indexPath.section),
              collectionView.cellForItem(at: indexPath) == nil else { return }
        collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: false)
        collectionView.layoutIfNeeded()
        scrubber.scheduleFade()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === collectionView else { return }
        updateHeaderAlpha()
        scrubber.update(progress: scrubberProgress())
        scrubber.reveal()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            applyReloadIfIdle()
            scrubber.scheduleFade()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        applyReloadIfIdle()
        scrubber.scheduleFade()
    }
}

extension PhotoGridViewController: ZoomTransitionEndpoint {

    private var transitionCell: PhotoCell? {
        guard let indexPath = transitionIndexPath else { return nil }
        return collectionView.cellForItem(at: indexPath) as? PhotoCell
    }

    func zoomTransitionImage() -> UIImage? {
        return transitionCell?.image
    }

    func zoomTransitionRect(in container: UIView) -> CGRect? {
        guard let cell = transitionCell, cell.image != nil else { return nil }
        return cell.convert(cell.bounds, to: container)
    }

    func zoomTransitionSetHidden(_ hidden: Bool) {
        hiddenCell?.isHidden = false
        hiddenCell = hidden ? transitionCell : nil
        hiddenCell?.isHidden = true
    }
}
