import XCTest

final class TimerFinishScreenTests: XCTestCase {

    private var app: XCUIApplication!

    // The hold asks for ten seconds, and that is what its countdown runs for.
    private let holdSeconds: TimeInterval = 10
    private let settle: TimeInterval = 20

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func openTimedDay() {
        app = .launched(.shortTimers)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Timed Core").tap()
        XCTAssertTrue(app.staticTexts["TIMED CORE"].waitForExistence(timeout: 5))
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

    private var ticks: XCUIElementQuery {
        app.ticks("Set complete", done: false)
    }

    // A hold is what the countdown measured, so that set may carry the time it
    // ran for. The tick stays the person's.
    @MainActor
    func testACountdownRunningOutOnAHeldSetLeavesTheTimeItMeasuredAndNothingElse() {
        openTimedDay()
        let ticked = ticks.count
        let time = app.textFields.firstMatch
        // A cell carries its target in its label, not its value, so a time in
        // it afterwards can only have come from the countdown.
        XCTAssertEqual(time.value as? String ?? "", "")
        startTheHold()

        XCTAssertTrue(app.staticTexts["Time is up. Tick the set when you are done."]
            .waitForExistence(timeout: holdSeconds + settle))

        XCTAssertTrue(app.staticTexts["Time left: 0:00"].exists)
        XCTAssertFalse(app.buttons["Pause"].exists)
        XCTAssertFalse(app.buttons["Resume"].exists)
        XCTAssertTrue(app.buttons["Reset"].exists)
        XCTAssertTrue(app.buttons["Stop"].exists)

        XCTAssertEqual(time.value as? String, "0:10")
        XCTAssertEqual(ticks.count, ticked)
        XCTAssertFalse(app.ticks("Set complete", done: true).firstMatch.exists)
        XCTAssertFalse(app.ticks("Exercise complete", done: true).firstMatch.exists)
    }

    // The pause between its sets is counted by the rest, so the movement
    // counted in reps offers no timer of its own: the two on this day are the
    // holds'.
    @MainActor
    func testAnExerciseCountedInRepsOffersNoCountdown() {
        openTimedDay()

        XCTAssertTrue(app.text(containing: "Bicep Curls").waitForExistence(timeout: 5))
        XCTAssertEqual(timers.count, 2)
        XCTAssertEqual(app.ticks("Exercise complete", done: false).count, 3)
    }

    // A hold that says no length has nothing to count down from, so it is
    // counted up, and stopping the watch is the measurement.
    @MainActor
    func testAHoldThatSaysNoLengthIsCountedUpAndStoppingItLogsTheTime() {
        openTimedDay()
        let start = timers.element(boundBy: 1)
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        app.scrollUntilHittable(start)
        start.tap()

        let held = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "^Time held: 0:0[2-9]$")
        ).firstMatch
        XCTAssertTrue(held.waitForExistence(timeout: 15))
        let stop = app.buttons["Stop"]
        app.scrollUntilHittable(stop)
        stop.tap()

        // The watch has gone, the time it read is in the set's cell, and
        // nothing was ticked for the person. With its one set held, that
        // movement has no hold left to time.
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: stop)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(timers.count, 1)
        let cell = app.textFields.matching(
            NSPredicate(format: "value MATCHES %@", "^0:0[2-9]$")
        ).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Time is up. Tick the set when you are done."].exists)
        XCTAssertFalse(app.ticks("Set complete", done: true).firstMatch.exists)
    }
}
