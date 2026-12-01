import XCTest

// The end of a countdown, said by the system when the app is not there to say it.
// This is the one test that lets the app reach the notification centre: every
// other launch is given a silent stand-in, so no prompt lands on their screens.
final class TimerAlertScreenTests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testARestThatEndsWithTheAppAwayIsSaidByANotification() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = XCUIApplication.launched(.shortTimers, arguments: ["-systemTimerAlerts"])
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Timed Core").tap()
        XCTAssertTrue(app.staticTexts["TIMED CORE"].waitForExistence(timeout: 5))

        // The second set on the day is the one counted in reps, and ticking it
        // starts its rest.
        let tick = app.ticks("Set complete", done: false).element(boundBy: 1)
        XCTAssertTrue(tick.waitForExistence(timeout: 5))
        app.scrollUntilHittable(tick)
        tick.tap()

        // Leave to notify is asked for the first time a rest runs, and not
        // again on a simulator that has already answered.
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 4) { allow.tap() }
        XCTAssertTrue(app.buttons["Skip the rest"].waitForExistence(timeout: 5))

        XCUIDevice.shared.press(.home)

        let said = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Rest is over"))
            .firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 40), "nothing said the rest was over")
    }

    // A plank is held with the phone on the floor, so the end of a hold is
    // said the same way, in its own words.
    @MainActor
    func testAHoldThatEndsWithTheAppAwayIsSaidByANotification() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = XCUIApplication.launched(.shortTimers, arguments: ["-systemTimerAlerts"])
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Timed Core").tap()
        XCTAssertTrue(app.staticTexts["TIMED CORE"].waitForExistence(timeout: 5))

        let start = app.buttons["Start timer"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        app.scrollUntilHittable(start)
        start.tap()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 2) { allow.tap() }

        XCUIDevice.shared.press(.home)

        let said = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Time is up"))
            .firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 30), "nothing said the hold was over")
    }

    // In front, the screen says it and plays its own tone, so the system has
    // nothing to add: one alarm for one rest, not two.
    @MainActor
    func testARestThatEndsWithTheAppInFrontShowsNoNotification() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = XCUIApplication.launched(.shortTimers, arguments: ["-systemTimerAlerts"])
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Timed Core").tap()
        XCTAssertTrue(app.staticTexts["TIMED CORE"].waitForExistence(timeout: 5))

        let tick = app.ticks("Set complete", done: false).element(boundBy: 1)
        XCTAssertTrue(tick.waitForExistence(timeout: 5))
        app.scrollUntilHittable(tick)
        tick.tap()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 4) { allow.tap() }
        let skip = app.buttons["Skip the rest"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))

        // The bar leaves when the rest runs out.
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: skip)
        waitForExpectations(timeout: 40)

        let said = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Rest is over"))
            .firstMatch
        XCTAssertFalse(said.waitForExistence(timeout: 3))
    }
}
