import XCTest

// A movement's page belongs to the movement it was opened on: an adjustment can
// leave another exercise in that place, and the page opened from a name must
// be the page of that name.
final class TutorialFollowsItsExerciseTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func openUnstartedDay() {
        app = .launched(.midWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Lower Body Power").tap()
        XCTAssertTrue(app.staticTexts["LOWER BODY POWER"].waitForExistence(timeout: 5))
    }

    // The name of the first movement, read off its menu button, which is
    // called after it.
    @MainActor
    private func firstMovement() -> String {
        let more = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "More for ")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        return String(more.label.dropFirst("More for ".count))
    }

    @MainActor
    func testASubstituteOpensItsOwnPageAndUndoBringsTheOriginalBack() {
        openUnstartedDay()
        let original = firstMovement()
        app.buttons["More for \(original)"].tap()
        app.buttons["Need an alternative?"].tap()
        XCTAssertTrue(app.staticTexts["Which exercise and what's available?"].waitForExistence(timeout: 5))

        let chip = app.buttons["None"]
        app.scrollUntilHittable(chip)
        chip.tap()
        let recommend = app.buttons["SHOW RECOMMENDATION"]
        app.scrollUntilHittable(recommend)
        recommend.tap()
        let apply = app.buttons["USE THIS WORKOUT"]
        XCTAssertTrue(apply.waitForExistence(timeout: 10))
        app.scrollUntilHittable(apply)
        apply.tap()

        XCTAssertTrue(app.staticTexts["LOWER BODY POWER"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Adjusted for today"].waitForExistence(timeout: 5))
        let substitute = firstMovement()
        XCTAssertNotEqual(substitute, original)

        // The name is the way to the movement's own page, and the page closes
        // back onto the workout.
        app.buttons[substitute].firstMatch.tap()
        XCTAssertTrue(app.buttons["How to"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["LOWER BODY POWER"].waitForExistence(timeout: 5))

        let undo = app.buttons["Undo adjustment"]
        app.scrollUntilHittable(undo)
        undo.tap()

        XCTAssertFalse(app.staticTexts["Adjusted for today"].waitForExistence(timeout: 3))
        XCTAssertEqual(firstMovement(), original)
    }
}
