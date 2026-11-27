import XCTest

final class JSONExportUITests: KeyaUITestCase {
    func testConfirmingJSONExportOpensTheSaveSheet() throws {
        try reachMainScreen()
        addToken(issuer: "ExportMe", account: "export@example.com", secret: "JBSWY3DPEHPK3PXPJBSWY3DP")
        openSettings(scrollingTo: "Export (backup)")
        button(containing: "Export (backup)").tap()
        XCTAssertTrue(app.staticTexts["Enter PIN to unlock"].waitForExistence(timeout: 5), app.debugDescription)
        enterPIN()

        let json = button(containing: "Export as JSON")
        XCTAssertTrue(json.waitForExistence(timeout: 5), app.debugDescription)
        json.tap()
        let warning = app.alerts["Unencrypted export"]
        XCTAssertTrue(warning.waitForExistence(timeout: 5), app.debugDescription)
        warning.buttons["Export"].tap()
        XCTAssertTrue(waitForDisappearance(warning), app.debugDescription)

        let save = app.buttons.matching(NSPredicate(format: "label IN %@", ["Save", "Move"])).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10),
                      "Confirming the export opens the save sheet\n\(app.debugDescription)")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(waitForDisappearance(save, timeout: 10), app.debugDescription)
        XCTAssertTrue(json.waitForExistence(timeout: 5), "Back on the export screen\n\(app.debugDescription)")
    }
}
