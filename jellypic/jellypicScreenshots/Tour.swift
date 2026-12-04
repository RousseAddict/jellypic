import UIKit
import XCTest

final class Tour {

    private static let timeout: TimeInterval = 60
    private static let indexingTimeout: TimeInterval = 180
    private static let nudges = 40
    private static let passwordPromptWait: TimeInterval = 15
    private static let pressAttempts = 4

    private let app: XCUIApplication
    private let settings: ShotSettings
    private var bandFloor: CGFloat = 0

    init(app: XCUIApplication, settings: ShotSettings) {
        self.app = app
        self.settings = settings
    }

    func run() throws {
        try signIn()
        for scene in settings.scenes {
            switch scene.kind {
            case .connect, .backup:
                continue
            case .grid:
                try showGrid(scene)
            case .viewer:
                try showViewer(scene)
            case .details:
                try showDetails(scene)
            case .video:
                try showVideo(scene)
            case .map:
                try showMap(scene)
            case .settings:
                try showSettings(scene)
            }
        }
        try signOut()
    }

    func recordFailure() {
        try? write(XCUIScreen.main.screenshot().image, named: "failure.png")
        try? app.debugDescription.write(to: settings.directory.appendingPathComponent("failure.txt"),
                                        atomically: true,
                                        encoding: .utf8)
    }

    private func signIn() throws {
        let server = try hittable(app.textFields, "the server address field")
        server.tap()
        server.typeText(settings.server)
        try shootAll(.connect)
        server.typeText("\n")

        let password = try hittable(app.secureTextFields, "the password field")
        let username = try hittable(app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Username")),
                                    "the username field")
        username.tap()
        username.typeText(settings.username)
        password.tap()
        password.typeText(settings.password + "\n")

        try tapText(settings.library)
        try press("Use this library")
        answerSavePasswordPrompt(within: Tour.passwordPromptWait)

        try chooseBackupMode()
        try waitForIndexing()
    }

    private func chooseBackupMode() throws {
        let choice = settings.backupChoice
        let row = try hittable(labelled(beginningWith: choice.rowTitle + ","),
                               "the \(choice.rowTitle) row of the backup card")
        row.tap()
        if choice == .automatic {
            allowPhotoAccessIfAsked()
        }
        try shootAll(.backup)
        try press("Done")
    }

    private func waitForIndexing() throws {
        bandFloor = try hittable(button("Settings"), "the grid").frame.maxY
        _ = try hittable(app.collectionViews.firstMatch.cells, "a photo in the grid")
        let indexing = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Indexing"))
        let deadline = Date().addingTimeInterval(Tour.indexingTimeout)
        while indexing.count > 0 {
            guard Date() < deadline else { throw TourError("the grid was still indexing after \(Int(Tour.indexingTimeout)) s") }
            pause(1)
        }
    }

    private func showGrid(_ scene: Scene) throws {
        if let key = scene.monthKey {
            try scroll(toMonth: key)
        }
        try shoot(scene)
    }

    private func showViewer(_ scene: Scene) throws {
        try openPhoto(at: scene.position ?? 1)
        try shoot(scene)
        try tapButton("Close")
    }

    private func showDetails(_ scene: Scene) throws {
        try openPhoto(at: scene.position ?? 1)
        try tapButton("Details")
        _ = try hittable(button("Share"), "the details card")
        try shoot(scene)
        try tapButton("Close", lowest: true)
        pause(1)
        try tapButton("Close")
    }

    private func showVideo(_ scene: Scene) throws {
        if let key = scene.monthKey {
            try scroll(toMonth: key)
        }
        let video = try search("a video in the grid") { grid in
            self.cellFrames(in: grid, where: self.isVideo).first
        }
        tap(video)
        _ = try hittable(button("Play"), "the video's Play button")
        try shoot(scene)
        try tapButton("Close")
    }

    private func showMap(_ scene: Scene) throws {
        try tapButton("Map")
        _ = try hittable(button("Close"), "the map")
        try shoot(scene)
        try tapButton("Close")
    }

    private func showSettings(_ scene: Scene) throws {
        try tapButton("Settings")
        _ = try hittable(button("Close"), "the Settings card")
        try shoot(scene)
        try tapButton("Close")
    }

    private func signOut() throws {
        try tapButton("Settings")
        let row = app.staticTexts.matching(NSPredicate(format: "label == %@", "Sign out")).firstMatch
        guard row.waitForExistence(timeout: Tour.timeout) else { throw TourError("no Sign out row in Settings") }
        row.tap()
        let confirm = app.alerts.firstMatch.buttons["Sign out"]
        guard confirm.waitForExistence(timeout: Tour.timeout) else { throw TourError("no sign-out confirmation") }
        confirm.tap()
        _ = try hittable(app.textFields, "the connect screen after signing out")
    }

    private func openPhoto(at position: Int) throws {
        let cells = cellFrames(in: try gridSnapshot())
        guard position <= cells.count else {
            throw TourError("photo \(position) asked for, \(cells.count) on screen")
        }
        tap(cells[position - 1])
        _ = try hittable(button("Details"), "the viewer")
    }

    private func scroll(toMonth key: String) throws {
        guard let title = MonthKey.title(for: key, locale: settings.locale) else {
            throw TourError("\(key) is not a month")
        }
        let header = try search("the \(title) header") { grid in
            self.descendants(of: grid).first { $0.elementType == .staticText && $0.label == title && self.isOnScreen($0.frame, in: grid) }?.frame
        }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: header.midX, dy: header.midY))
            .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: header.midX, dy: bandFloor + 8 + header.height / 2)))
        pause(1)
    }

    private func search(_ what: String, _ probe: (XCUIElementSnapshot) -> CGRect?) throws -> CGRect {
        for older in [true, false] {
            for _ in 0..<Tour.nudges {
                if let frame = probe(try gridSnapshot()) {
                    return frame
                }
                nudge(older: older)
            }
        }
        if let frame = probe(try gridSnapshot()) {
            return frame
        }
        throw TourError("\(what) is nowhere in the grid")
    }

    private func nudge(older: Bool) {
        let grid = app.collectionViews.firstMatch
        let low = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let high = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        if older {
            low.press(forDuration: 0.1, thenDragTo: high)
        } else {
            high.press(forDuration: 0.1, thenDragTo: low)
        }
        pause(0.5)
    }

    private func gridSnapshot() throws -> XCUIElementSnapshot {
        return try app.collectionViews.firstMatch.snapshot()
    }

    private func cellFrames(in grid: XCUIElementSnapshot,
                            where test: (XCUIElementSnapshot) -> Bool = { _ in true }) -> [CGRect] {
        return grid.children
            .filter { $0.elementType == .cell && isOnScreen($0.frame, in: grid) && test($0) }
            .map { $0.frame }
            .sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    private func isOnScreen(_ frame: CGRect, in grid: XCUIElementSnapshot) -> Bool {
        return frame.minY >= bandFloor && frame.maxY <= grid.frame.maxY
    }

    private func isVideo(_ cell: XCUIElementSnapshot) -> Bool {
        return descendants(of: cell).contains {
            $0.elementType == .staticText && $0.label.range(of: "^[0-9]+:[0-9]{2}$", options: .regularExpression) != nil
        }
    }

    private func descendants(of snapshot: XCUIElementSnapshot) -> [XCUIElementSnapshot] {
        return snapshot.children.flatMap { [$0] + descendants(of: $0) }
    }

    private func tap(_ frame: CGRect) {
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.midY))
            .tap()
    }

    private func answerSavePasswordPrompt(within seconds: TimeInterval) {
        let prompt = savePasswordPrompt()
        guard prompt.waitForExistence(timeout: seconds) else { return }
        dismissSavePasswordPrompt()
    }

    private func dismissSavePasswordPrompt() {
        let prompt = savePasswordPrompt()
        guard prompt.exists else { return }
        let notNow = prompt.buttons.matching(NSPredicate(format: "label == %@", "Not Now")).firstMatch
        guard notNow.waitForExistence(timeout: 5), notNow.isHittable else { return }
        notNow.tap()
        pause(1)
    }

    private func savePasswordPrompt() -> XCUIElement {
        return app.sheets.matching(NSPredicate(format: "label == %@", "Save Password?")).firstMatch
    }

    private func allowPhotoAccessIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 5) else { return }
        let fullAccess = NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "full access", "all photos")
        let allow = alert.buttons.matching(fullAccess).firstMatch
        if allow.exists {
            allow.tap()
        }
    }

    private func shootAll(_ kind: Scene.Kind) throws {
        for scene in settings.scenes where scene.kind == kind {
            try shoot(scene)
        }
    }

    private func shoot(_ scene: Scene) throws {
        pause(settings.settle)
        try write(XCUIScreen.main.screenshot().image, named: scene.fileName)
    }

    private func write(_ image: UIImage, named name: String) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        format.preferredRange = .standard
        let flattened = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(at: .zero)
        }
        guard let data = flattened.pngData() else { throw TourError("could not encode \(name)") }
        try FileManager.default.createDirectory(at: settings.directory, withIntermediateDirectories: true)
        try data.write(to: settings.directory.appendingPathComponent(name))
    }

    private func tapText(_ text: String) throws {
        try hittable(app.staticTexts.matching(NSPredicate(format: "label == %@", text)), "\"\(text)\"").tap()
    }

    private func press(_ text: String) throws {
        let query = app.staticTexts.matching(NSPredicate(format: "label == %@", text))
        for _ in 0..<Tour.pressAttempts {
            try hittable(query, "\"\(text)\"").tap()
            let deadline = Date().addingTimeInterval(5)
            repeat {
                pause(0.5)
                dismissSavePasswordPrompt()
                if !query.firstMatch.exists {
                    return
                }
            } while Date() < deadline
        }
        throw TourError("\"\(text)\" did nothing after \(Tour.pressAttempts) taps")
    }

    private func tapButton(_ label: String, lowest: Bool = false) throws {
        try hittable(button(label), "the \(label) button", lowest: lowest).tap()
    }

    private func button(_ label: String) -> XCUIElementQuery {
        return app.buttons.matching(NSPredicate(format: "label == %@", label))
    }

    private func labelled(beginningWith prefix: String) -> XCUIElementQuery {
        return app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix))
    }

    private func hittable(_ query: XCUIElementQuery, _ what: String, lowest: Bool = false) throws -> XCUIElement {
        let deadline = Date().addingTimeInterval(Tour.timeout)
        repeat {
            dismissSavePasswordPrompt()
            let candidates = query.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
            let pick = lowest ? candidates.max(by: { $0.frame.minY < $1.frame.minY }) : candidates.first
            if let element = pick {
                return element
            }
            pause(0.5)
        } while Date() < deadline
        throw TourError("\(what) never appeared")
    }

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }
}
