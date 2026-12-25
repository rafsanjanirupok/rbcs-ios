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
        let allow = home.buttons["Allow"]
        if allow.waitForExistence(timeout: 20) { allow.tap() }
        sleep(3)
        shot("1-page")
        let menu = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "মেনু")).allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(menu)
        menu?.tap()
        sleep(2)
        shot("2-menu")
        app.buttons["ব্যবহারকারীর মেনু"].firstMatch.tap()
        sleep(2)
        shot("2b-account")
        app.buttons["লাইভ অ্যাক্টিভিটি ও সতর্কবার্তা"].firstMatch.tap()
        sleep(2)
        shot("2c-settings")
        app.swipeUp()
        sleep(1)
        shot("2d-settings")
        app.buttons.matching(identifier: "close").firstMatch.tap()
        sleep(1)
        XCUIDevice.shared.press(.home)
        sleep(4)
        shot("3-home")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.5)
        sleep(1)
        shot("4-island")
        XCUIDevice.shared.press(.home)
        sleep(120) // closed: trucks keep coming
        let top = home.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)), low = home.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8))
        top.press(forDuration: 0.1, thenDragTo: low)
        sleep(4)
        shot("5-notifications")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(3)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        shot("6-wide-menu")
        XCUIDevice.shared.orientation = .portrait
    }
}
