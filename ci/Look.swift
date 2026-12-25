import XCTest

/// Opens the app on a pretend website, uses it as a person would and takes pictures. Runs on GitHub's simulators only.
final class Look: XCTestCase {
    private let app = XCUIApplication(), home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func shot(_ name: String) {
        let folder = ProcessInfo.processInfo.environment["SHOTS"]!
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }

    @discardableResult private func tap(_ label: String, exact: Bool = true) -> Bool {
        let all = app.buttons.matching(NSPredicate(format: exact ? "label == %@" : "label CONTAINS %@", label))
        guard all.firstMatch.waitForExistence(timeout: 8), let hit = all.allElementsBoundByIndex.first(where: { $0.isHittable }) else { XCTFail("no button \(label)"); return false }
        hit.tap()
        sleep(1)
        return true
    }
    private func close() { app.buttons.matching(NSPredicate(format: "identifier == 'close' OR label IN {'Close','বন্ধ করুন','Cancel'}")).firstMatch.tap(); sleep(1) }

    func testLook() throws {
        continueAfterFailure = true
        app.launchEnvironment = ["RBCS_DEMO": "1", "RBCS_OUT": ProcessInfo.processInfo.environment["SHOTS"]! + "/out.txt"]
        app.launch()
        let allow = home.buttons["Allow"]
        if allow.waitForExistence(timeout: 20) { allow.tap() }
        sleep(2)
        shot("01-home")
        app.swipeUp()
        sleep(1)
        shot("02-home-lower")
        app.swipeDown()
        app.swipeDown()
        if app.tabBars.buttons["কাজ"].exists || app.buttons["কাজ"].exists {
            tap("কাজ"); shot("03-work")
            if tap("গেট এন্ট্রি করুন", exact: false) { sleep(1); shot("04-gate-form"); close() }
        } else { // the side menu of a wide screen
            tap("গেট ও আলু জমা", exact: false); tap("গেট এন্ট্রি", exact: false)
        }
        shot("05-gate")
        app.swipeUp()
        sleep(1)
        shot("06-gate-lower")
        if app.buttons["মেনু"].exists { tap("মেনু") }
        shot("07-menu")
        if tap("মজুত ও পকেট", exact: false) { shot("08-menu-open"); if tap("মজুতের অবস্থান") { sleep(1); shot("09-pockets"); if tap("1-1-2", exact: false) { sleep(1); shot("10-pocket"); close() } } }
        if app.buttons["হোম"].exists { tap("হোম") }
        tap("অ্যাকাউন্ট")
        shot("11-account")
        if tap("লাইভ অ্যাক্টিভিটি ও সতর্কবার্তা") { shot("12-settings"); close() }
        tap("আলো বা অন্ধকার")
        shot("13-home-dark")
        if app.buttons["কাজ"].exists { tap("কাজ"); shot("14-dark-gate") }
        tap("আলো বা অন্ধকার")
        XCUIDevice.shared.press(.home)
        sleep(4)
        shot("15-closed")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.5)
        sleep(1)
        shot("16-island")
        XCUIDevice.shared.press(.home)
        sleep(120) // closed: trucks keep coming
        let top = home.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)), low = home.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8))
        top.press(forDuration: 0.1, thenDragTo: low)
        sleep(4)
        shot("17-notifications")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(2)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        shot("18-wide")
        XCUIDevice.shared.orientation = .portrait
    }
}
