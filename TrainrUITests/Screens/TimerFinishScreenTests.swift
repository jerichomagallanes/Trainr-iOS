import XCTest

final class TimerFinishScreenTests: XCTestCase {

    private var app: XCUIApplication!

    // The hold asks for five seconds, and that is what its countdown runs for.
    private let holdSeconds: TimeInterval = 5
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

        XCTAssertEqual(time.value as? String, "0:05")
        XCTAssertEqual(ticks.count, ticked)
        XCTAssertFalse(app.ticks("Set complete", done: true).firstMatch.exists)
        XCTAssertFalse(app.ticks("Exercise complete", done: true).firstMatch.exists)
    }

    // The pause between its sets is counted by the rest, so the movement
    // counted in reps offers no countdown of its own: the one on this day is
    // the hold's.
    @MainActor
    func testAnExerciseCountedInRepsOffersNoCountdown() {
        openTimedDay()

        XCTAssertTrue(app.text(containing: "Bicep Curls").waitForExistence(timeout: 5))
        XCTAssertEqual(timers.count, 1)
        XCTAssertEqual(app.ticks("Exercise complete", done: false).count, 2)
    }
}
