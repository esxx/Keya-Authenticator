import XCTest

@MainActor
class KeyaUITestCase: XCTestCase {
    let pin = "123456"
    let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchArguments = ["-UITestIgnoreScreenCapture", "-UITestResetState"]
        app.launch()
    }

    func reachMainScreen() throws {
        if app.staticTexts["Create a 6-digit PIN"].waitForExistence(timeout: 5) {
            enterPIN()
            XCTAssertTrue(app.staticTexts["Confirm"].waitForExistence(timeout: 3))
            let confirmEntry = app.otherElements.matching(NSPredicate(format: "label == %@", "Confirm PIN")).firstMatch
            XCTAssertTrue(confirmEntry.waitForExistence(timeout: 3), app.debugDescription)
            enterPIN()
        } else if app.staticTexts["Enter PIN to unlock"].exists {
            enterPIN()
        }
        guard app.buttons["Add"].waitForExistence(timeout: 5) else {
            throw XCTSkip("Could not reach the token list; the app may be locked with a PIN other than the test PIN\n\(app.debugDescription)")
        }
    }

    func addToken(
        issuer: String,
        account: String,
        secret: String,
        period: String? = nil,
        dismissBackupNudge: Bool = true
    ) {
        app.buttons["Add"].tap()
        dismissSystemAlertIfPresent()

        let manual = button(containing: "Enter the secret key manually")
        XCTAssertTrue(manual.waitForExistence(timeout: 5), app.debugDescription)
        manual.tap()

        focusAndType(app.textFields["e.g. AWS, GitHub, Google..."], issuer)
        focusAndType(app.textFields["e.g. you@example.com"], account)

        if let period {
            button(containing: "Advanced options").tap()
            focusAndType(app.textFields["30"], period)
        }

        focusAndType(app.secureTextFields["Base32 encoded key"], secret + "\n")

        let formAddButton = app.buttons.matching(NSPredicate(format: "label == 'Add' AND identifier != 'plus'")).firstMatch
        XCTAssertTrue(formAddButton.waitForExistence(timeout: 3), app.debugDescription)
        formAddButton.tap()

        let duplicate = app.alerts["Duplicate token"]
        if duplicate.waitForExistence(timeout: 2) {
            duplicate.buttons["Add anyway"].tap()
        }

        let backupNudge = app.alerts["Back up your tokens"]
        if dismissBackupNudge, backupNudge.waitForExistence(timeout: 3) {
            backupNudge.buttons["Later"].tap()
        }
    }

    func openSettings(scrollingTo target: String) {
        let candidates = ["Settings", "gearshape"]
        for label in candidates where app.buttons[label].exists {
            app.buttons[label].tap()
            break
        }
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5), app.debugDescription)
        let targetButton = button(containing: target)
        for _ in 0 ..< 5 where !(targetButton.exists && targetButton.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(targetButton.exists && targetButton.isHittable, app.debugDescription)
    }

    func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    func backButton(to title: String) -> XCUIElement {
        let backIdentifier = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 ? "BackButton" : ""
        return app.navigationBars.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label == %@", backIdentifier, title)
        ).firstMatch
    }

    func element(labelContaining text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func focusAndType(_ field: XCUIElement, _ text: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        field.typeText(text)
    }

    func enterPIN() {
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "PIN keyboard should appear")
        app.typeText(pin)
    }

    func waitUntilSettled(_ element: XCUIElement, timeout: TimeInterval = 5) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), app.debugDescription)
        let deadline = Date().addingTimeInterval(timeout)
        var previous = element.frame
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.25)
            let current = element.frame
            if current == previous, element.isHittable {
                return
            }
            previous = current
        }
        XCTFail("\(element) did not settle\n\(app.debugDescription)")
    }

    func dismissSystemAlertIfPresent() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 2) {
            alert.buttons.allElementsBoundByIndex.last?.tap()
        }
    }
}
