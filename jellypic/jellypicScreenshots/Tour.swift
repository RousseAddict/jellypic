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
        _ = try hittable(button("Settings"), "the grid")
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
        let cell = try search("a video in the grid") { self.visibleCells().first(where: self.isVideo) }
        cell.tap()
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
        let cells = visibleCells()
        guard position <= cells.count else {
            throw TourError("photo \(position) asked for, \(cells.count) on screen")
        }
        cells[position - 1].tap()
        _ = try hittable(button("Details"), "the viewer")
    }

    private func scroll(toMonth key: String) throws {
        guard let title = MonthKey.title(for: key, locale: settings.locale) else {
            throw TourError("\(key) is not a month")
        }
        let header = app.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch
        let found = try search("the \(title) header") { header.exists && header.isHittable ? header : nil }
        let grid = app.collectionViews.firstMatch
        let top = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            .withOffset(CGVector(dx: 0, dy: bandBottom() - grid.frame.minY + 8))
        found.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: top)
        pause(1)
    }

    private func search(_ what: String, _ probe: () -> XCUIElement?) throws -> XCUIElement {
        for older in [true, false] {
            for _ in 0..<Tour.nudges {
                if let element = probe() {
                    return element
                }
                nudge(older: older)
            }
        }
        if let element = probe() {
            return element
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

    private func visibleCells() -> [XCUIElement] {
        let floor = bandBottom()
        let ceiling = app.windows.firstMatch.frame.maxY
        return app.collectionViews.firstMatch.cells.allElementsBoundByIndex
            .filter { $0.exists && $0.isHittable && $0.frame.minY >= floor && $0.frame.maxY <= ceiling }
            .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
    }

    private func isVideo(_ cell: XCUIElement) -> Bool {
        let duration = NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9]{2}")
        return cell.staticTexts.matching(duration).count > 0
    }

    private func bandBottom() -> CGFloat {
        return button("Settings").firstMatch.frame.maxY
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
                let label = query.firstMatch
                if !(label.exists && label.isHittable) {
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
