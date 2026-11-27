import XCTest

final class DeleteTokenPINUITests: KeyaUITestCase {
    func testCancellingThePINKeepsTheToken() throws {
        try reachMainScreen()
        addToken(issuer: "KeepMe", account: "keep@example.com", secret: "JBSWY3DPEHPK3PXPJBSWY3DP")

        let row = app.staticTexts["KeepMe"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        row.swipeLeft()
        button(containing: "Delete").tap()

        XCTAssertTrue(app.staticTexts["Enter PIN to unlock"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(waitForDisappearance(app.staticTexts["Enter PIN to unlock"]), app.debugDescription)
        XCTAssertFalse(app.sheets.firstMatch.waitForExistence(timeout: 2),
                       "Cancelling the PIN shows no delete confirmation\n\(app.debugDescription)")
        XCTAssertTrue(row.exists, "Cancelling the PIN keeps the token\n\(app.debugDescription)")
    }

    func testWithAppLockOffDeleteStillAsksForPIN() throws {
        try reachMainScreen()
        addToken(issuer: "NoLock", account: "nolock@example.com", secret: "JBSWY3DPEHPK3PXPJBSWY3DP")

        openSettings(scrollingTo: "App lock")
        button(containing: "App lock").tap()
        if app.staticTexts["Enter PIN to unlock"].waitForExistence(timeout: 3) {
            enterPIN()
        }
        let pinSwitch = app.switches["PIN"]
        XCTAssertTrue(pinSwitch.waitForExistence(timeout: 5), app.debugDescription)
        pinSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(pinSwitch.value as? String, "0", "App lock is off\n\(app.debugDescription)")
        backButton(to: "Settings").tap()
        app.buttons["Close"].tap()

        let row = app.staticTexts["NoLock"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        row.swipeLeft()
        button(containing: "Delete").tap()
        XCTAssertTrue(app.staticTexts["Enter PIN to unlock"].waitForExistence(timeout: 5),
                      "Deleting a token asks for the PIN even with App lock off\n\(app.debugDescription)")
        enterPIN()
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        app.sheets.buttons["Delete"].tap()
        XCTAssertTrue(waitForDisappearance(row), app.debugDescription)
    }

    func testWithAppLockOffForgotPINIsOfferedAndCancelKeepsToken() throws {
        try reachMainScreen()
        addToken(issuer: "Forgot", account: "forgot@example.com", secret: "JBSWY3DPEHPK3PXPJBSWY3DP")

        openSettings(scrollingTo: "App lock")
        button(containing: "App lock").tap()
        if app.staticTexts["Enter PIN to unlock"].waitForExistence(timeout: 3) {
            enterPIN()
        }
        let pinSwitch = app.switches["PIN"]
        XCTAssertTrue(pinSwitch.waitForExistence(timeout: 5), app.debugDescription)
        pinSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(pinSwitch.value as? String, "0", "App lock is off\n\(app.debugDescription)")
        backButton(to: "Settings").tap()

        button(containing: "App lock").tap()
        XCTAssertTrue(app.staticTexts["Enter PIN to unlock"].waitForExistence(timeout: 5), app.debugDescription)
        assertForgotPINOfferedAndCancel()
        backButton(to: "Settings").tap()
        app.buttons["Close"].tap()

        let row = app.staticTexts["Forgot"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        row.swipeLeft()
        button(containing: "Delete").tap()
        XCTAssertTrue(app.staticTexts["Enter PIN to unlock"].waitForExistence(timeout: 5), app.debugDescription)
        assertForgotPINOfferedAndCancel()
        app.buttons["Cancel"].tap()
        XCTAssertTrue(waitForDisappearance(app.staticTexts["Enter PIN to unlock"]), app.debugDescription)
        XCTAssertTrue(row.exists, "Cancelling the erase keeps the token\n\(app.debugDescription)")
    }

    private func assertForgotPINOfferedAndCancel(file: StaticString = #filePath, line: UInt = #line) {
        let forgot = app.buttons["Forgot PIN?"]
        XCTAssertTrue(forgot.waitForExistence(timeout: 5), "The PIN prompt offers Forgot PIN?\n\(app.debugDescription)",
                      file: file, line: line)
        forgot.tap()
        let alert = app.alerts["Erase Keya's data?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), app.debugDescription, file: file, line: line)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(waitForDisappearance(alert), app.debugDescription, file: file, line: line)
    }
}
