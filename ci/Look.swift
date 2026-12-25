import XCTest

/// Opens the app with made-up numbers and takes pictures. Runs on GitHub's simulators only.
final class Look: XCTestCase {
    private let app = XCUIApplication(), home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func shot(_ name: String) {
        let folder = ProcessInfo.processInfo.environment["SHOTS"]!
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }

    func testLook() throws {
        continueAfterFailure = true
        app.launchEnvironment = ["RBCS_DEMO": ProcessInfo.processInfo.environment["DEMO"]!, "RBCS_OUT": ProcessInfo.processInfo.environment["SHOTS"]! + "/out.txt"]
        app.launch()
        sleep(14)
        shot("1-page")
        let menu = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "মেনু")).allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(menu)
        menu?.tap()
        sleep(2)
        shot("2-menu")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        shot("3-wide-menu")
        XCUIDevice.shared.press(.home)
        sleep(2)
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        shot("4-home")
        let top = home.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)), low = home.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8))
        top.press(forDuration: 0.1, thenDragTo: low)
        sleep(12)
        shot("5-notifications")
        XCUIDevice.shared.press(.home)
        sleep(2)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.5)
        sleep(1)
        shot("6-island")
        app.launchEnvironment["RBCS_WIDE"] = "1"
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        sleep(14)
        shot("7-wide-page")
        XCUIDevice.shared.orientation = .portrait
    }
}
