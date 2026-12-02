import XCTest

extension XCUIApplication {

    // Finish with sets still unticked asks what to do with them; logging them
    // as prescribed finishes the whole day, the way the slide used to.
    @MainActor
    func finishAsPrescribed() {
        let finish = buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "the workout has no Finish button")
        finish.tap()
        let logAll = buttons["Log them as prescribed"]
        XCTAssertTrue(logAll.waitForExistence(timeout: 5), "Finish asked nothing about the sets left")
        logAll.tap()
    }
}
