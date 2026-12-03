import XCTest

// How long the session has taken, in the strip under the workout's top bar. It
// is found by what it is called, which is also what a screen reader says: the
// figures alone would be a time with nothing to say what of.
final class SessionClockScreenTests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func clock(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Workout time: "))
            .firstMatch
    }

    @MainActor
    func testTheClockStartsWithTheFirstSetAndIsStillCountingAfterLeavingTheWorkout() {
        let app = XCUIApplication.launched(.midWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Lower Body Power").tap()
        XCTAssertTrue(app.staticTexts["LOWER BODY POWER"].waitForExistence(timeout: 5))

        // Nobody has started, so there is nothing to time.
        XCTAssertFalse(clock(in: app).exists)

        let tick = app.ticks("Set complete", done: false).firstMatch
        app.scrollUntilHittable(tick)
        tick.tap()
        XCTAssertTrue(clock(in: app).waitForExistence(timeout: 5))

        // The start is the day's, not the screen's: leaving loses nothing, and
        // the plan says a workout is under way where its start button was.
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 10))
        let bar = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Workout in progress, Lower Body Power")
        ).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        XCTAssertFalse(app.button(startingWith: "START").exists)

        bar.tap()
        XCTAssertTrue(app.staticTexts["LOWER BODY POWER"].waitForExistence(timeout: 5))
        XCTAssertTrue(clock(in: app).waitForExistence(timeout: 5))
    }
}
