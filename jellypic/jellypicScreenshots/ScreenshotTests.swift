import XCTest

final class ScreenshotTests: XCTestCase {

    func testStoreScreenshots() throws {
        continueAfterFailure = false
        let settings = try ShotSettings(environment: ProcessInfo.processInfo.environment)

        let app = XCUIApplication()
        app.launchArguments = settings.launchArguments
        app.launch()

        let tour = Tour(app: app, settings: settings)
        do {
            try tour.run()
        } catch {
            tour.recordFailure()
            XCTFail(error.localizedDescription)
        }
    }
}
