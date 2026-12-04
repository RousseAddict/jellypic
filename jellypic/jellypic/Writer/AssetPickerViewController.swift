import Photos
import UIKit

final class AssetPickerViewController: UIViewController {

    private struct MonthSection {
        let monthKey: String
        let first: Int
        var count: Int
        var chosen: Int

        var isFullyChosen: Bool {
            return chosen == count
        }
    }

    private static let bandHeight: CGFloat = 56
    private static let scrubberInset: CGFloat = 72
    private static let scrubberClearance: CGFloat = 20
    private static let pillBottomInset: CGFloat = 24

    private let services: AppServices

    private let layout = UICollectionViewFlowLayout()
    private var collectionView: UICollectionView!
    private let cancelButton = FloatingButton(glyph: CloseGlyphView(), label: "Close")
    private let addMoreButton = CapsuleTextButton()
    private let countPill = SquircleView()
    private let countLabel = UILabel()
    private let noticeLabel = UILabel()
    private let pill = SendPillButton()
    private let scrubber = MonthScrubberView()

    private let imageManager = PHCachingImageManager()
    private let requestOptions = PHImageRequestOptions()

    private var assets = PHFetchResult<PHAsset>()
    private var sections: [MonthSection] = []
    private var chosen = Set<String>()
    private var order: [String] = []

    private var thumbnailPixels = 0
    private var horizontalInset: CGFloat = 0
    private var isPillVisible = false
    private var access = PhotoAccess.denied
    private var isObservingLibrary = false

    init(services: AppServices) {
        self.services = services
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    deinit {
        stopCachingThumbnails()
        if isObservingLibrary {
            PHPhotoLibrary.shared().unregisterChangeObserver(self)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildHierarchy()
        applyPalette()
        requestAccess()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateItemSize()
    }

    private func buildHierarchy() {
        requestOptions.deliveryMode = .opportunistic
        requestOptions.resizeMode = .fast
        requestOptions.isNetworkAccessAllowed = false

        layout.minimumInteritemSpacing = GridMetrics.spacing
        layout.minimumLineSpacing = GridMetrics.spacing
        layout.sectionInset = UIEdgeInsets(top: 0, left: 0, bottom: 96, right: 0)

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.alwaysBounceVertical = true
        collectionView.showsVerticalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.prefetchDataSource = self
        collectionView.register(AssetGridCell.self,
                                forCellWithReuseIdentifier: AssetGridCell.reuseIdentifier)
        collectionView.register(PickerMonthHeaderView.self,
                                forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                                withReuseIdentifier: PickerMonthHeaderView.reuseIdentifier)
        collectionView.contentInset = UIEdgeInsets(top: AssetPickerViewController.bandHeight,
                                                   left: 0,
                                                   bottom: 0,
                                                   right: 0)
        view.addSubview(collectionView)

        noticeLabel.font = Typography.body
        noticeLabel.adjustsFontForContentSizeCategory = true
        noticeLabel.textAlignment = .center
        noticeLabel.numberOfLines = 0
        noticeLabel.isHidden = true
        noticeLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(noticeLabel)

        scrubber.onScrub = { [weak self] progress in self?.scrubTo(progress) }
        scrubber.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrubber)

        cancelButton.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cancelButton)

        addMoreButton.title = "Add More"
        addMoreButton.isHidden = true
        addMoreButton.addTarget(self, action: #selector(addMore), for: .touchUpInside)
        addMoreButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(addMoreButton)

        countPill.isCapsule = true
        countPill.strokeWidth = 0.5
        countPill.isHidden = true
        countPill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(countPill)

        countLabel.font = Typography.capsule
        countLabel.adjustsFontForContentSizeCategory = true
        countLabel.textAlignment = .center
        countLabel.lineBreakMode = .byTruncatingTail
        countLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countPill.addSubview(countLabel)

        let centeredCount = countPill.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        centeredCount.priority = .defaultHigh

        pill.alpha = 0
        pill.addTarget(self, action: #selector(send), for: .touchUpInside)
        pill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pill)

        NSLayoutConstraint.activate([
            cancelButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            cancelButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor,
                                                  constant: 12),

            addMoreButton.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),
            addMoreButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor,
                                                    constant: -12),

            countPill.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),
            centeredCount,
            countPill.leadingAnchor.constraint(greaterThanOrEqualTo: cancelButton.trailingAnchor,
                                               constant: 8),
            countPill.trailingAnchor.constraint(lessThanOrEqualTo: addMoreButton.leadingAnchor,
                                                constant: -8),

            countLabel.leadingAnchor.constraint(equalTo: countPill.leadingAnchor,
                                                constant: CapsuleTextButton.horizontalPadding),
            countLabel.trailingAnchor.constraint(equalTo: countPill.trailingAnchor,
                                                 constant: -CapsuleTextButton.horizontalPadding),
            countLabel.topAnchor.constraint(equalTo: countPill.topAnchor,
                                            constant: CapsuleTextButton.verticalPadding),
            countLabel.bottomAnchor.constraint(equalTo: countPill.bottomAnchor,
                                               constant: -CapsuleTextButton.verticalPadding),

            noticeLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            noticeLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            noticeLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            noticeLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),

            scrubber.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor,
                                          constant: AssetPickerViewController.scrubberInset),
            scrubber.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                                             constant: -(AssetPickerViewController.pillBottomInset
                                                 + SendPillButton.height
                                                 + AssetPickerViewController.scrubberClearance)),
            scrubber.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrubber.widthAnchor.constraint(equalToConstant: MonthScrubberView.width),

            pill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pill.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                                         constant: -AssetPickerViewController.pillBottomInset)
        ])
    }

    private func applyPalette() {
        let palette = Theme.palette
        view.backgroundColor = palette.background
        collectionView.backgroundColor = palette.background
        noticeLabel.textColor = palette.textSecondary
        countPill.fillColor = palette.surface
        countPill.strokeColor = palette.hairline
        countPill.applyFloatingShadow(palette)
        countLabel.textColor = palette.textPrimary
        view.applyThemeRecursively(palette)
    }

    private func requestAccess() {
        PhotoAccess.request { [weak self] access in
            guard let self = self else { return }
            self.access = access
            guard access.allowsLibraryRead else {
                self.showNotice(BackupUploadError.permissionDenied.text)
                return
            }
            self.addMoreButton.isHidden = access != .limited
            self.observeLibraryIfLimited()
            self.loadAssets()
        }
    }

    private func observeLibraryIfLimited() {
        guard access == .limited, !isObservingLibrary else { return }
        isObservingLibrary = true
        PHPhotoLibrary.shared().register(self)
    }

    private func loadAssets() {
        hideNotice()

        let collections = PHAssetCollection.fetchAssetCollections(with: .smartAlbum,
                                                                  subtype: .smartAlbumUserLibrary,
                                                                  options: nil)
        guard let library = collections.firstObject else {
            showNotice(emptyNoticeText())
            return
        }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        assets = PHAsset.fetchAssets(in: library, options: options)

        var built: [MonthSection] = []
        let current = chosen
        assets.enumerateObjects { asset, index, _ in
            let key = AssetExporter.monthKey(for: asset.creationDate)
            let isChosen = current.contains(asset.localIdentifier) ? 1 : 0
            if let last = built.last, last.monthKey == key {
                built[built.count - 1].count += 1
                built[built.count - 1].chosen += isChosen
            } else {
                built.append(MonthSection(monthKey: key, first: index, count: 1, chosen: isChosen))
            }
        }
        sections = built
        pruneSelection()
        updateCount()
        updatePill()

        guard !sections.isEmpty else {
            showNotice(emptyNoticeText())
            return
        }
        collectionView.reloadData()
        scrubber.reveal()
        scrubber.scheduleFade()
    }

    private func pruneSelection() {
        guard !order.isEmpty else { return }
        var present = Set<String>()
        assets.enumerateObjects { asset, _, _ in present.insert(asset.localIdentifier) }
        guard !chosen.isSubset(of: present) else { return }
        chosen.formIntersection(present)
        order.removeAll { !present.contains($0) }
    }

    private func emptyNoticeText() -> String {
        return access == .limited
            ? "Jellypic can only see the photos you gave it access to. Tap Add More to choose some."
            : "No photos on this device."
    }

    private func showNotice(_ text: String) {
        noticeLabel.text = text
        noticeLabel.isHidden = false
        collectionView.isHidden = true
        scrubber.isHidden = true
    }

    private func hideNotice() {
        noticeLabel.isHidden = true
        collectionView.isHidden = false
        scrubber.isHidden = false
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
        layout.sectionInset = UIEdgeInsets(top: 0, left: inset, bottom: 96, right: inset)
        layout.headerReferenceSize = CGSize(width: collectionView.bounds.width,
                                            height: MonthHeaderView.height)
        layout.invalidateLayout()

        guard thumbnailPixels != pixels else { return }
        thumbnailPixels = pixels
        stopCachingThumbnails()
        collectionView.reloadData()
    }

    private func stopCachingThumbnails() {
        guard access.allowsLibraryRead else { return }
        imageManager.stopCachingImagesForAllAssets()
    }

    private func asset(at indexPath: IndexPath) -> PHAsset {
        return assets.object(at: sections[indexPath.section].first + indexPath.item)
    }

    private func thumbnailSize() -> CGSize {
        return CGSize(width: thumbnailPixels, height: thumbnailPixels)
    }

    private func updateCount() {
        countLabel.text = order.isEmpty ? "Select photos" : "\(order.count) selected"
        countPill.isHidden = false
    }

    private static func monthActionTitle(for section: MonthSection) -> String {
        return section.isFullyChosen ? "Deselect" : "Select"
    }

    private func toggleMonth(at index: Int) {
        guard index < sections.count else { return }
        let section = sections[index]
        let selecting = !section.isFullyChosen
        let range = IndexSet(integersIn: section.first..<(section.first + section.count))
        let identifiers = assets.objects(at: range).map { $0.localIdentifier }

        if selecting {
            for identifier in identifiers where chosen.insert(identifier).inserted {
                order.append(identifier)
            }
            sections[index].chosen = section.count
        } else {
            let removed = Set(identifiers)
            chosen.subtract(removed)
            order.removeAll { removed.contains($0) }
            sections[index].chosen = 0
        }

        for indexPath in collectionView.indexPathsForVisibleItems where indexPath.section == index {
            let cell = collectionView.cellForItem(at: indexPath) as? AssetGridCell
            cell?.setChosen(selecting, animated: true)
        }
        refreshMonthAction(at: index)
        updateCount()
        updatePill()
    }

    private func refreshMonthAction(at index: Int) {
        let indexPath = IndexPath(item: 0, section: index)
        guard index < sections.count,
              let header = collectionView.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader,
                                                           at: indexPath) as? PickerMonthHeaderView else { return }
        header.setActionTitle(AssetPickerViewController.monthActionTitle(for: sections[index]))
    }

    private func updatePill() {
        pill.title = "Send \(order.count)"
        setPillVisible(!order.isEmpty)
    }

    private func setPillVisible(_ visible: Bool) {
        guard visible != isPillVisible else { return }
        isPillVisible = visible
        if visible {
            pill.transform = CGAffineTransform(translationX: 0, y: 8)
        }
        UIView.animate(withDuration: 0.2,
                       delay: 0,
                       options: [.beginFromCurrentState],
                       animations: {
                        self.pill.alpha = visible ? 1 : 0
                        self.pill.transform = visible
                            ? .identity
                            : CGAffineTransform(translationX: 0, y: 8)
                       },
                       completion: nil)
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
        guard let section = collectionView.indexPathsForVisibleItems.map({ $0.section }).min(),
              section < sections.count else { return nil }
        return MonthKey.shortTitle(for: sections[section].monthKey)
    }

    @objc private func cancel() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func addMore() {
        PhotoAccess.presentLimitedPicker(from: self)
    }

    @objc private func send() {
        guard !order.isEmpty else { return }

        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: order, options: nil)
        var selected: [PHAsset] = []
        fetched.enumerateObjects { asset, _, _ in selected.append(asset) }
        guard !selected.isEmpty else { return }

        guard services.upload.enqueue(selected) else {
            let reason = services.upload.availability.unavailableReason ?? BackupUploadError.notReady.text
            let alert = UIAlertController(title: "Not sent", message: reason, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
            present(alert, animated: true, completion: nil)
            return
        }
        dismiss(animated: true, completion: nil)
    }
}

extension AssetPickerViewController: PHPhotoLibraryChangeObserver {

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async { [weak self] in
            self?.stopCachingThumbnails()
            self?.loadAssets()
        }
    }
}

extension AssetPickerViewController: UICollectionViewDataSource {

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        return sections.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        numberOfItemsInSection section: Int) -> Int {
        return sections[section].count
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: AssetGridCell.reuseIdentifier,
                                                      for: indexPath) as! AssetGridCell
        let asset = self.asset(at: indexPath)
        cell.configure(asset: asset,
                       pixels: thumbnailPixels,
                       chosen: chosen.contains(asset.localIdentifier),
                       palette: Theme.palette,
                       manager: imageManager,
                       options: requestOptions)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind,
                                                                     withReuseIdentifier: PickerMonthHeaderView.reuseIdentifier,
                                                                     for: indexPath) as! PickerMonthHeaderView
        let section = sections[indexPath.section]
        header.configure(title: MonthKey.title(for: section.monthKey),
                         actionTitle: AssetPickerViewController.monthActionTitle(for: section),
                         palette: Theme.palette,
                         horizontalInset: horizontalInset)
        let index = indexPath.section
        header.onAction = { [weak self] in
            self?.toggleMonth(at: index)
        }
        return header
    }
}

extension AssetPickerViewController: UICollectionViewDataSourcePrefetching {

    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        guard thumbnailPixels > 0 else { return }
        imageManager.startCachingImages(for: indexPaths.map { asset(at: $0) },
                                        targetSize: thumbnailSize(),
                                        contentMode: .aspectFill,
                                        options: requestOptions)
    }

    func collectionView(_ collectionView: UICollectionView,
                        cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        guard thumbnailPixels > 0 else { return }
        imageManager.stopCachingImages(for: indexPaths.map { asset(at: $0) },
                                       targetSize: thumbnailSize(),
                                       contentMode: .aspectFill,
                                       options: requestOptions)
    }
}

extension AssetPickerViewController: UICollectionViewDelegate {

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)

        let identifier = asset(at: indexPath).localIdentifier
        if chosen.remove(identifier) != nil {
            order.removeAll { $0 == identifier }
            sections[indexPath.section].chosen -= 1
        } else {
            chosen.insert(identifier)
            order.append(identifier)
            sections[indexPath.section].chosen += 1
        }

        let cell = collectionView.cellForItem(at: indexPath) as? AssetGridCell
        cell?.setChosen(chosen.contains(identifier), animated: true)
        refreshMonthAction(at: indexPath.section)
        updateCount()
        updatePill()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === collectionView else { return }
        scrubber.update(progress: scrubberProgress())
        scrubber.reveal()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            scrubber.scheduleFade()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        scrubber.scheduleFade()
    }
}

private final class BandTextButton: UIControl, Themed {

    private let label = UILabel()

    var title: String = "" {
        didSet { label.text = title }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        label.font = Typography.button
        label.adjustsFontForContentSizeCategory = true
        label.isUserInteractionEnabled = false
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 44),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16)
        ])

        applyTheme(Theme.palette)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.5 : 1 }
    }

    func applyTheme(_ palette: ThemePalette) {
        label.textColor = palette.textPrimary
    }
}

private final class CapsuleTextButton: UIControl, Themed {

    static let horizontalPadding: CGFloat = 14
    static let verticalPadding: CGFloat = 9

    private let surface = SquircleView()
    private let label = UILabel()
    private var palette = Theme.palette

    var touchInsets = UIEdgeInsets(top: -4, left: -2, bottom: -4, right: -2)

    var title: String = "" {
        didSet { label.text = title }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        setContentCompressionResistancePriority(.required, for: .horizontal)

        surface.isCapsule = true
        surface.strokeWidth = 0.5
        surface.isUserInteractionEnabled = false
        surface.translatesAutoresizingMaskIntoConstraints = false
        addSubview(surface)

        label.font = Typography.capsule
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.isUserInteractionEnabled = false
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor),

            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CapsuleTextButton.horizontalPadding),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -CapsuleTextButton.horizontalPadding),
            label.topAnchor.constraint(equalTo: topAnchor, constant: CapsuleTextButton.verticalPadding),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -CapsuleTextButton.verticalPadding)
        ])

        applyTheme(palette)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return bounds.inset(by: touchInsets).contains(point)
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
        return isHighlighted ? palette.discFill : palette.surface
    }

    func applyTheme(_ palette: ThemePalette) {
        self.palette = palette
        surface.fillColor = fill
        surface.strokeColor = palette.hairline
        surface.applyFloatingShadow(palette)
        label.textColor = palette.textPrimary
    }
}

private final class SendPillButton: UIControl, Themed {

    static let height: CGFloat = 48

    private static let rimWidth: CGFloat = 1.5

    private let surface = SquircleView()
    private let content = UIStackView()
    private let arrow = UpArrowGlyphView()
    private let label = UILabel()
    private var palette = Theme.palette

    var title: String = "" {
        didSet { label.text = title }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        surface.isCapsule = true
        surface.strokeWidth = SendPillButton.rimWidth
        surface.isUserInteractionEnabled = false
        surface.translatesAutoresizingMaskIntoConstraints = false
        addSubview(surface)

        label.font = Typography.button
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center

        content.axis = .horizontal
        content.alignment = .center
        content.spacing = 8
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        content.addArrangedSubview(arrow)
        content.addArrangedSubview(label)
        addSubview(content)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: SendPillButton.height),

            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor),

            arrow.widthAnchor.constraint(equalToConstant: arrow.glyphSize.width),
            arrow.heightAnchor.constraint(equalToConstant: arrow.glyphSize.height),

            content.centerYAnchor.constraint(equalTo: centerYAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24)
        ])

        applyTheme(palette)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: 0.12) {
                self.content.alpha = self.isHighlighted ? 0.6 : 1
            }
        }
    }

    func applyTheme(_ palette: ThemePalette) {
        self.palette = palette
        surface.fillColor = palette.primaryAction
        surface.strokeColor = palette.onPrimaryAction
        surface.applyFloatingShadow(palette)
        arrow.color = palette.onPrimaryAction
        label.textColor = palette.onPrimaryAction
    }
}

private final class PickerMonthHeaderView: UICollectionReusableView {

    static let reuseIdentifier = "PickerMonthHeaderView"

    private let label = UILabel()
    private let actionButton = BandTextButton()
    private var leading: NSLayoutConstraint!
    private var trailing: NSLayoutConstraint!

    var onAction: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)

        label.font = Typography.headline
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        actionButton.addTarget(self, action: #selector(actionTapped), for: .touchUpInside)
        actionButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(actionButton)

        leading = label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16)
        trailing = actionButton.trailingAnchor.constraint(equalTo: trailingAnchor)

        NSLayoutConstraint.activate([
            leading,
            trailing,
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            label.trailingAnchor.constraint(lessThanOrEqualTo: actionButton.leadingAnchor),
            actionButton.centerYAnchor.constraint(equalTo: label.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        onAction = nil
    }

    func configure(title: String, actionTitle: String, palette: ThemePalette, horizontalInset: CGFloat) {
        leading.constant = 16 + horizontalInset
        trailing.constant = -horizontalInset
        backgroundColor = palette.background
        label.textColor = palette.textPrimary
        label.text = title
        actionButton.title = actionTitle
        actionButton.applyTheme(palette)
    }

    func setActionTitle(_ title: String) {
        actionButton.title = title
    }

    @objc private func actionTapped() {
        onAction?()
    }
}
