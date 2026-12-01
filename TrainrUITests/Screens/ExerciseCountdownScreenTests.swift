import XCTest

// A movement's own countdown. It times a hold, so it is offered where there is
// one: on a movement measured in time, for the next set still to do.
final class ExerciseCountdownScreenTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    // The one day of the week with a hold still to do: a countdown times a
    // hold, so this is where there is one to start.
    @MainActor
    private func openDayWithAHold() {
        app = .launched(.midWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Cardio & Core").tap()
        XCTAssertTrue(app.staticTexts["CARDIO & CORE"].waitForExistence(timeout: 5))
    }

    private var timers: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label == %@", "Start timer"))
    }

    @MainActor
    private func startTheHold() {
        let start = timers.firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        app.scrollUntilHittable(start)
        start.tap()
    }

    @MainActor
    func testOnlyTheMovementMeasuredInTimeOffersATimer() {
        openDayWithAHold()

        XCTAssertEqual(app.ticks("Exercise complete", done: false).count, 4)
        XCTAssertEqual(timers.count, 1)
    }

    @MainActor
    func testTickingAnExerciseMarksItAndTakesItsTimerAway() {
        openDayWithAHold()
        XCTAssertEqual(timers.count, 1)
        let done = app.ticks("Exercise complete", done: true).count

        // The first movement still to do is the one with the hold.
        app.ticks("Exercise complete", done: false).firstMatch.tap()

        let ticked = app.ticks("Exercise complete", done: true)
        XCTAssertTrue(ticked.element(boundBy: done).waitForExistence(timeout: 3))
        XCTAssertEqual(timers.count, 0)
    }

    @MainActor
    func testATimerCountsDownAndOffersPauseResetAndStop() {
        openDayWithAHold()
        startTheHold()

        XCTAssertTrue(app.staticTexts["Exercise in progress…"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Pause"].exists)
        XCTAssertTrue(app.buttons["Reset"].exists)
        XCTAssertTrue(app.buttons["Stop"].exists)

        app.buttons["Pause"].tap()
        XCTAssertTrue(app.staticTexts["Timer paused"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Resume"].exists)

        app.buttons["Stop"].tap()
        XCTAssertTrue(app.buttons["Start timer"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Timer paused"].exists)
    }

    @MainActor
    func testATimerCanBeResetWithoutBeingAbandoned() {
        openDayWithAHold()
        XCTAssertFalse(app.buttons["Reset"].exists)
        startTheHold()
        XCTAssertTrue(app.staticTexts["Exercise in progress…"].waitForExistence(timeout: 3))

        let clock = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "^Time left: [0-9]+:[0-9]{2}$")
        ).firstMatch
        let top = clock.label
        Thread.sleep(forTimeInterval: 2.2)
        XCTAssertNotEqual(clock.label, top)

        app.buttons["Reset"].tap()

        XCTAssertTrue(app.staticTexts["Timer paused"].waitForExistence(timeout: 3))
        XCTAssertTrue(clock.label.hasSuffix(":00"))
        XCTAssertTrue(app.buttons["Resume"].exists)
    }
}
