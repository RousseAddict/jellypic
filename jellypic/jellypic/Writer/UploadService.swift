import Foundation
import Photos
import UIKit

enum BackupMode: Int {
    case manual = 1
    case automatic = 2
}

enum BackupAvailability {
    case unknown
    case notInstalled
    case incompatible
    case notConfigured
    case blocked(String)
    case ready(UploadTarget)

    var allowsAutomatic: Bool {
        switch self {
        case .notInstalled, .incompatible:
            return false
        case .unknown, .notConfigured, .blocked, .ready:
            return true
        }
    }

    var unavailableReason: String? {
        switch self {
        case .notInstalled:
            return "Requires the upload plugin on your server"
        case .incompatible:
            return "Update the upload plugin on your server"
        case .notConfigured:
            guard let library = Preferences.libraryName else {
                return BackupUploadError.refusalText("NOT_CONFIGURED")
            }
            return "“\(library)” is not open for upload on your server"
        case .blocked(let reason):
            return reason
        case .unknown, .ready:
            return nil
        }
    }
}

enum SendBlocker {
    case server(String)
    case serverUnchecked
    case photoAccess

    var message: String {
        switch self {
        case .server(let reason):
            return reason + "."
        case .serverUnchecked:
            return "Your server could not be checked."
        case .photoAccess:
            return "Jellypic has no access to your photos."
        }
    }

    var actionTitle: String {
        switch self {
        case .server:
            return "Set up"
        case .serverUnchecked:
            return "Try again"
        case .photoAccess:
            return "Open Settings"
        }
    }
}

enum HeicStatus: Equatable {
    case unknown
    case notInstalled
    case decoding
    case off(String?)
}

enum BackupUploadError: Error {
    case notReady
    case permissionDenied
    case photoUnavailable
    case unauthorized
    case waitingForWiFi
    case refused(String)
    case stopped(String)

    var text: String {
        switch self {
        case .notReady:
            return "Your server is not ready to take photos yet."
        case .permissionDenied:
            return "Jellypic cannot read your photos. Allow access in the Settings app."
        case .photoUnavailable:
            return "No photo on this device could be read."
        case .unauthorized:
            return "Your session expired. Sign in again to continue."
        case .waitingForWiFi:
            return "Waiting for Wi-Fi to send your photos."
        case .refused(let reason):
            return reason + "."
        case .stopped(let code):
            return BackupUploadError.refusalText(code) + "."
        }
    }

    var needsAttention: Bool {
        guard case .waitingForWiFi = self else { return true }
        return false
    }

    var needsServerSetup: Bool {
        switch self {
        case .notReady:
            return true
        case .stopped(let code):
            return code != "INSUFFICIENT_STORAGE"
        case .permissionDenied, .photoUnavailable, .unauthorized, .waitingForWiFi, .refused:
            return false
        }
    }

    static func from(_ failure: AssetExportFailure) -> BackupUploadError {
        switch failure {
        case .denied:
            return .permissionDenied
        case .noAsset, .noResource, .notLocal:
            return .photoUnavailable
        case .write:
            return .refused("Could not stage the photo on this device")
        }
    }

    static func from(_ failure: UploadFailure) -> BackupUploadError {
        switch failure {
        case .unauthorized:
            return .unauthorized
        case .offline:
            return .waitingForWiFi
        case .transient:
            return .refused("Your server did not answer")
        case .stopQueue(let code):
            return .stopped(code)
        case .rejected(let code):
            return .refused(refusalText(code))
        }
    }

    static func refusalText(_ reason: String?) -> String {
        switch reason {
        case "READ_ONLY_MOUNT"?:
            return "Your server's photo folder is read-only"
        case "PERMISSION_DENIED"?:
            return "Your server is not allowed to write to the photo folder"
        case "PATH_MISSING"?:
            return "The photo folder is missing on your server"
        case "NOT_CONFIGURED"?, "UNKNOWN_TARGET"?:
            return "No library on your server is open for upload"
        case "FORBIDDEN"?:
            return "Your Jellyfin account is not allowed to upload here"
        case "TARGET_NOT_WRITABLE"?:
            return "Your server could not write to the photo folder"
        case "INSUFFICIENT_STORAGE"?:
            return "Your server has run out of space"
        case "HASH_MISMATCH"?:
            return "The photo was damaged on the way to your server"
        case "UNSUPPORTED_TYPE"?:
            return "Your server does not accept this kind of file"
        case "EMPTY_BODY"?:
            return "The photo arrived empty"
        case "TOO_LARGE"?:
            return "The photo is larger than your server accepts"
        case "INCOMPATIBLE"?:
            return "Update the upload plugin on your server"
        default:
            return "Your server refused the upload folder"
        }
    }
}

protocol UploadService: AnyObject {

    var credentials: JellyfinCredentials? { get set }
    var onTokenRejected: (() -> Void)? { get set }

    var mode: BackupMode { get set }
    var availability: BackupAvailability { get }
    var sendBlocker: SendBlocker? { get }
    var heicStatus: HeicStatus { get }
    var needsOnboarding: Bool { get }
    var queueState: UploadQueueState { get }
    var lastSweepAt: Date? { get }
    var lastSweepResult: String? { get }
    var catchUp: CatchUpState { get }

    func beginCatchUp()
    func declineCatchUp()
    func refreshAvailability(completion: @escaping () -> Void)
    func refreshHeicStatus(completion: @escaping () -> Void)
    func markOnboardingSeen()
    func localPhotoCount() -> Int?
    func enqueue(_ assets: [PHAsset]) -> Bool
    func resumeQueue()
    func stopQueue()
    func clearQueue()
    func performBackgroundSweep(completion: @escaping (Bool) -> Void)
    func handleBackgroundEvents(identifier: String, completionHandler: @escaping () -> Void)
    func reset()
}

final class JellyfinUploadService: UploadService {

    private enum Key {
        static let mode = "backupMode"
        static let watermark = "backupWatermark"
        static let watermarkIdentifier = "backupWatermarkIdentifier"
        static let lastSweepAt = "backupLastSweepAt"
        static let lastSweepResult = "backupLastSweepResult"
        static let onboardingSeen = "backupOnboardingSeen"
    }

    private let client: UploadClient
    private let exporter: AssetExporter
    private let queue: UploadQueue
    private let catchUpEngine: LibraryCatchUp
    private let defaults = UserDefaults.standard

    private(set) var availability: BackupAvailability = .unknown
    private(set) var heicStatus: HeicStatus = .unknown

    init(identity: DeviceIdentity) {
        let client = UploadClient(identity: identity)
        let exporter = AssetExporter()
        let queue = UploadQueue(client: client, exporter: exporter)

        self.client = client
        self.exporter = exporter
        self.queue = queue
        self.catchUpEngine = LibraryCatchUp(client: client, exporter: exporter, queue: queue)

        catchUpEngine.resolveTarget = { [weak self] completion in
            guard let self = self else {
                completion(nil)
                return
            }
            self.refreshAvailability {
                guard case .ready(let target) = self.availability else {
                    completion(nil)
                    return
                }
                completion(target.id)
            }
        }

        client.onBackgroundEventsFinished = { [weak self] in
            guard let self = self else { return }
            self.queue.persistNow()
            self.performBackgroundSweep { _ in }
        }

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(applicationDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)

        client.adoptInFlight { [weak self] live in
            guard let self = self else { return }
            self.exporter.sweep(keeping: Set(live.map { AssetExporter.stagedName(for: $0) }))
            self.queue.adopt(inFlight: live)
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    var credentials: JellyfinCredentials? {
        get { return client.credentials }
        set { client.credentials = newValue }
    }

    var onTokenRejected: (() -> Void)? {
        get { return client.onTokenRejected }
        set { client.onTokenRejected = newValue }
    }

    var mode: BackupMode {
        get { return BackupMode(rawValue: defaults.integer(forKey: Key.mode)) ?? .manual }
        set {
            if newValue == .automatic && mode != .automatic {
                let watermark = Date()
                defaults.set(watermark, forKey: Key.watermark)
                defaults.removeObject(forKey: Key.watermarkIdentifier)
                catchUpEngine.offer(from: watermark)
            } else if newValue != .automatic {
                catchUpEngine.suspend()
            }
            defaults.set(newValue.rawValue, forKey: Key.mode)
        }
    }

    var sendBlocker: SendBlocker? {
        if let reason = availability.unavailableReason {
            return .server(reason)
        }
        guard case .ready = availability else { return .serverUnchecked }
        return PhotoAccess.wasRefused ? .photoAccess : nil
    }

    var queueState: UploadQueueState {
        return queue.state
    }

    var lastSweepAt: Date? {
        return defaults.object(forKey: Key.lastSweepAt) as? Date
    }

    var lastSweepResult: String? {
        return defaults.string(forKey: Key.lastSweepResult)
    }

    var catchUp: CatchUpState {
        return catchUpEngine.state
    }

    func beginCatchUp() {
        catchUpEngine.begin()
    }

    func declineCatchUp() {
        catchUpEngine.decline()
    }

    func refreshAvailability(completion: @escaping () -> Void) {
        client.targets { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let targets):
                self.availability = JellyfinUploadService.resolve(targets)
            case .failure(.notInstalled):
                self.availability = .notInstalled
            case .failure(.incompatible):
                self.availability = .incompatible
            case .failure(.unknown):
                break
            }
            completion()
        }
    }

    func refreshHeicStatus(completion: @escaping () -> Void) {
        client.heicStatus { [weak self] status in
            guard let self = self else { return }
            if status != .unknown {
                self.heicStatus = status
            }
            completion()
        }
    }

    var needsOnboarding: Bool {
        let hasChosenMode = BackupMode(rawValue: defaults.integer(forKey: Key.mode)) != nil
        return !hasChosenMode && !defaults.bool(forKey: Key.onboardingSeen)
    }

    func markOnboardingSeen() {
        defaults.set(true, forKey: Key.onboardingSeen)
    }

    func localPhotoCount() -> Int? {
        guard PhotoAccess.current.allowsLibraryRead,
              let library = PHAssetCollection.fetchAssetCollections(with: .smartAlbum,
                                                                    subtype: .smartAlbumUserLibrary,
                                                                    options: nil).firstObject else { return nil }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        return PHAsset.fetchAssets(in: library, options: options).count
    }

    func enqueue(_ assets: [PHAsset]) -> Bool {
        guard case .ready(let target) = availability else { return false }
        queue.enqueue(assets.map { $0.localIdentifier }, targetId: target.id, picked: true)
        return true
    }

    func resumeQueue() {
        resumeCatchUpIfAllowed()

        let state = queue.state
        guard state.pending > 0, !state.isRunning else { return }
        guard state.stopReason != nil else {
            startQueue()
            return
        }
        refreshAvailability { [weak self] in self?.startQueue() }
    }

    func stopQueue() {
        queue.stop()
    }

    func clearQueue() {
        queue.clear()
    }

    func performBackgroundSweep(completion: @escaping (Bool) -> Void) {
        guard mode == .automatic, PhotoAccess.current.allowsAutomaticBackup else {
            completion(false)
            return
        }

        refreshAvailability { [weak self] in
            guard let self = self else {
                completion(false)
                return
            }
            guard case .ready = self.availability else {
                self.recordSweep("your server could not be reached")
                completion(false)
                return
            }

            let found = self.enqueueNewAssets()
            self.recordSweep(JellyfinUploadService.sweepResultText(found))
            self.queue.persistNow()
            completion(found > 0)
        }
    }

    func handleBackgroundEvents(identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == UploadClient.backgroundSessionIdentifier else {
            completionHandler()
            return
        }
        client.storeBackgroundCompletion(completionHandler)
    }

    func reset() {
        queue.clear()
        catchUpEngine.reset()
        defaults.removeObject(forKey: Key.mode)
        availability = .unknown
        heicStatus = .unknown
        defaults.removeObject(forKey: Key.onboardingSeen)
        defaults.removeObject(forKey: Key.watermark)
        defaults.removeObject(forKey: Key.watermarkIdentifier)
        defaults.removeObject(forKey: Key.lastSweepAt)
        defaults.removeObject(forKey: Key.lastSweepResult)
    }

    @objc private func applicationDidBecomeActive() {
        performBackgroundSweep { [weak self] _ in
            self?.resumeCatchUpIfAllowed()
        }
    }

    private func resumeCatchUpIfAllowed() {
        guard mode == .automatic else { return }
        catchUpEngine.resumeIfNeeded()
    }

    private func enqueueNewAssets() -> Int {
        guard case .ready(let target) = availability,
              let watermark = defaults.object(forKey: Key.watermark) as? Date,
              let library = PHAssetCollection.fetchAssetCollections(with: .smartAlbum,
                                                                    subtype: .smartAlbumUserLibrary,
                                                                    options: nil).firstObject else { return 0 }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d AND creationDate >= %@",
                                        PHAssetMediaType.image.rawValue,
                                        watermark as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]

        let sent = defaults.string(forKey: Key.watermarkIdentifier)
        var identifiers: [String] = []
        var lastDate: Date?

        PHAsset.fetchAssets(in: library, options: options).enumerateObjects { asset, _, _ in
            guard asset.localIdentifier != sent else { return }
            identifiers.append(asset.localIdentifier)
            lastDate = asset.creationDate ?? lastDate
        }

        guard let last = identifiers.last else { return 0 }

        queue.enqueue(identifiers, targetId: target.id, picked: false)
        if let lastDate = lastDate {
            defaults.set(lastDate, forKey: Key.watermark)
        }
        defaults.set(last, forKey: Key.watermarkIdentifier)
        return identifiers.count
    }

    private func recordSweep(_ result: String) {
        defaults.set(Date(), forKey: Key.lastSweepAt)
        defaults.set(result, forKey: Key.lastSweepResult)
    }

    private static func sweepResultText(_ found: Int) -> String {
        switch found {
        case 0:
            return "nothing new"
        case 1:
            return "1 photo queued"
        default:
            return "\(found) photos queued"
        }
    }

    private func startQueue() {
        guard case .ready(let target) = availability else { return }
        queue.resume(target: target)
    }

    private static func resolve(_ targets: [UploadTarget]) -> BackupAvailability {
        guard let target = targets.first(where: { $0.id == Preferences.libraryId }),
              target.reason != "NOT_CONFIGURED" else {
            return .notConfigured
        }
        guard target.isWritable else {
            return .blocked(BackupUploadError.refusalText(target.reason))
        }
        return .ready(target)
    }
}
