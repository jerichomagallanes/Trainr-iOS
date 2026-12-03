import XCTest

// Shaping the week by hand, end to end: what is changed in the editor is what
// the plan shows afterwards, and nothing is changed until it is saved.
final class BuildYourOwnWeekTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func openPlan(_ fixture: Fixture = .freshWeek) {
        app = .launched(fixture)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
    }

    @MainActor
    private func openEditor(for title: String = "Full Body Strength") {
        app.buttons["Options for \(title)"].tap()
        app.buttons["Edit workout"].tap()
        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))
    }

    // The name of the weekday a number of days from today, as the app writes it.
    private func weekday(daysFromToday offset: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "EEEE"
        return formatter.string(from: Date().addingTimeInterval(Double(offset) * 86_400))
    }

    // The card behind the button opens the workout. The button must not.
    @MainActor
    func testADaysMenuOpensTheMenuAndNotTheWorkout() {
        openPlan()

        app.buttons["Options for Full Body Strength"].tap()

        XCTAssertTrue(app.buttons["Edit workout"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Duplicate"].exists)
        XCTAssertTrue(app.buttons["Delete"].exists)
        XCTAssertFalse(app.staticTexts["FULL BODY STRENGTH"].exists)
    }

    // A finished workout is a record: it can be copied and nothing else.
    @MainActor
    func testAFinishedWorkoutOffersACopyAndNothingThatWouldChangeIt() {
        openPlan(.midWeek)

        app.buttons["Options for Full Body Strength"].tap()

        XCTAssertTrue(app.buttons["Duplicate"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Edit workout"].exists)
        XCTAssertFalse(app.buttons["Delete"].exists)
    }

    @MainActor
    func testRemovingAMovementAndSavingChangesTheCardOnThePlan() {
        openPlan()
        XCTAssertTrue(app.button(containing: "Full Body Strength, Not started, 39 mins, 6 Exercises").exists)
        openEditor()

        app.buttons["Options for Goblet Squats"].tap()
        app.buttons["Remove"].tap()
        XCTAssertFalse(app.buttons["Goblet Squats"].exists)
        app.buttons["SAVE WORKOUT"].tap()

        XCTAssertTrue(app.button(containing: "Full Body Strength, Not started").waitForExistence(timeout: 5))
        XCTAssertTrue(app.button(containing: "5 Exercises").exists)
    }

    // Nothing is saved until Save, so leaving with changes says so first, and
    // leaving anyway leaves the plan as it was.
    @MainActor
    func testClosingWithChangesAsksAndDiscardingLeavesThePlanAlone() {
        openPlan()
        openEditor()

        app.buttons["Options for Goblet Squats"].tap()
        app.buttons["Remove"].tap()
        app.buttons["Close"].tap()

        XCTAssertTrue(app.alerts["Leave without saving?"].waitForExistence(timeout: 3))
        app.alerts.buttons["Discard changes"].tap()

        XCTAssertTrue(app.button(containing: "Full Body Strength, Not started, 39 mins, 6 Exercises")
            .waitForExistence(timeout: 5))
    }

    @MainActor
    func testClosingAnUntouchedWorkoutJustCloses() {
        openPlan()
        openEditor()

        app.buttons["Close"].tap()

        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    // Replacing ends on the tap: the movement that was tapped is the one in
    // the workout, in the place of the one it replaced.
    @MainActor
    func testReplacingPutsTheChosenMovementInThePlaceOfTheOld() {
        openPlan()
        openEditor()

        app.buttons["Options for Goblet Squats"].tap()
        app.buttons["Replace"].tap()
        XCTAssertTrue(app.staticTexts["REPLACE EXERCISE"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Suggested"].exists)

        let search = app.textFields["Search exercises"]
        search.tap()
        search.typeText("front squat")
        app.button(containing: "Front Squat, Quadriceps").tap()

        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Front Squat"].exists)
        XCTAssertFalse(app.buttons["Goblet Squats"].exists)
        XCTAssertTrue(app.text(containing: "6 Exercises").exists)
    }

    // A movement is in a workout once, so one already there says so.
    @MainActor
    func testAddingTicksMovementsAndCountsThemOnTheButton() {
        openPlan()
        openEditor()

        app.swipeUp(velocity: .fast)
        app.swipeUp(velocity: .fast)
        app.swipeUp(velocity: .fast)
        app.buttons["ADD EXERCISE"].tap()
        XCTAssertTrue(app.staticTexts["ADD EXERCISES"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["ADD EXERCISES"].isEnabled)

        let search = app.textFields["Search exercises"]
        search.tap()
        search.typeText("plank")
        XCTAssertTrue(app.button(containing: "Plank, Already in this workout").waitForExistence(timeout: 3))
        app.button(containing: "Side Plank, Abdominals").tap()

        app.buttons["ADD 1 EXERCISE"].tap()

        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.text(containing: "7 Exercises").exists)
    }

    // The exercise page opens from the name, to read; there is nothing to add
    // on a movement that is already in the workout.
    @MainActor
    func testAMovementsNameOpensHowItIsDoneAndItsHistory() {
        openPlan()
        openEditor()

        app.buttons["Plank"].firstMatch.swipeUpUntilHittable(in: app)
        app.buttons["Plank"].firstMatch.tap()

        XCTAssertTrue(app.staticTexts["PLANK"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["ADD TO WORKOUT"].exists)
        app.buttons["History"].tap()
        XCTAssertTrue(app.text(containing: "Nothing logged yet").waitForExistence(timeout: 3))
    }

    @MainActor
    func testTheReorderListHasAHandleForEachMovementAndNoArrows() {
        openPlan()
        openEditor()

        app.buttons["Options for Goblet Squats"].tap()
        app.buttons["Reorder exercises"].tap()

        XCTAssertTrue(app.staticTexts["Drag a handle to change the order."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Reorder Goblet Squats"].exists)
        XCTAssertTrue(app.buttons["Reorder Plank"].exists)
        XCTAssertFalse(app.button(containing: "Move Goblet Squats").exists)

        // Dragged from the top to below the second row, it is second.
        let first = app.buttons["Reorder Goblet Squats"]
        let third = app.buttons["Reorder Bent-Over Rows"]
        first.press(forDuration: 0.3, thenDragTo: third)
        app.buttons["DONE"].tap()

        let squats = app.buttons["Goblet Squats"].frame.minY
        let press = app.buttons["Dumbbell Floor Press"].frame.minY
        XCTAssertGreaterThan(squats, press)
    }

    @MainActor
    func testDeletingAsksFirstAndOnlyThenRemovesTheWorkout() {
        openPlan()

        app.buttons["Options for Lower Body Power"].tap()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.alerts["Delete this workout?"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.button(containing: "Lower Body Power").exists)

        app.alerts.buttons["Delete workout"].tap()

        XCTAssertTrue(app.button(containing: "Cardio & Core").waitForExistence(timeout: 5))
        XCTAssertFalse(app.button(containing: "Lower Body Power, Not started").exists)
    }

    // Tomorrow has no workout in the fresh week, so it is the first day offered.
    @MainActor
    func testAWorkoutBuiltOnAFreeDayJoinsThePlanUnderWhatItTrains() {
        openPlan()

        app.swipeUp(velocity: .fast)
        app.buttons["ADD A WORKOUT"].tap()
        XCTAssertTrue(app.staticTexts["Which day?"].waitForExistence(timeout: 5))
        app.button(containing: weekday(daysFromToday: 1)).tap()

        XCTAssertTrue(app.staticTexts["NEW WORKOUT"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["SAVE WORKOUT"].isEnabled)
        app.buttons["ADD EXERCISE"].tap()
        let search = app.textFields["Search exercises"]
        search.tap()
        search.typeText("bench press (barbell)")
        app.button(containing: "Bench Press (Barbell), Chest").firstMatch.tap()
        app.buttons["ADD 1 EXERCISE"].tap()
        app.buttons["SAVE WORKOUT"].tap()

        XCTAssertTrue(app.button(containing: "\(weekday(daysFromToday: 1)), Chest, Not started")
            .waitForExistence(timeout: 5))
    }

    @MainActor
    func testACopyLandsOnTheDayThatWasChosen() {
        openPlan()

        app.buttons["Options for Full Body Strength"].tap()
        app.buttons["Duplicate"].tap()
        XCTAssertTrue(app.text(containing: "Copy Full Body Strength").waitForExistence(timeout: 5))
        app.button(containing: weekday(daysFromToday: 1)).tap()

        XCTAssertTrue(app.button(containing: "\(weekday(daysFromToday: 1)), Full Body Strength, Not started")
            .waitForExistence(timeout: 5))
    }

    @MainActor
    func testBuildingYourOwnWeekClearsWhatWasNotTrainedOnceYouSaySo() {
        openPlan()

        app.buttons["Workout plan options"].tap()
        app.buttons["Build my own week"].tap()
        XCTAssertTrue(app.alerts["Build your own week?"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.button(containing: "Full Body Strength").exists)

        app.alerts.buttons["Clear and build"].tap()

        XCTAssertTrue(app.staticTexts["No workouts this week yet"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["ADD A WORKOUT"].exists)
    }

    // MARK: - Rest and supersets

    // One row says what the rest is and changes it.
    @MainActor
    func testAMovementsRestIsChosenFromItsOwnRow() {
        openPlan()
        openEditor()

        let rest = app.button(containing: "Rest between sets")
        rest.swipeUpUntilHittable(in: app)
        rest.tap()
        app.buttons["Off"].tap()

        XCTAssertTrue(app.button(containing: "Rest between sets: Off").waitForExistence(timeout: 3))
    }

    // Both movements say which superset they are in, and the menu of either
    // offers the way out of it instead of the way in.
    @MainActor
    func testASupersetIsMadeByChoosingWhatToDoItWithAndNamedOnBoth() {
        openPlan()
        openEditor()

        app.buttons["Options for Goblet Squats"].tap()
        app.buttons["Add to superset"].tap()
        XCTAssertTrue(app.staticTexts["Superset with"].waitForExistence(timeout: 5))
        // The sheet's own row: the card of the same name is still behind it,
        // and is the one of the two that cannot be tapped.
        let named = app.buttons.matching(NSPredicate(format: "label == %@", "Bent-Over Rows"))
        XCTAssertTrue(named.firstMatch.waitForExistence(timeout: 3))
        let row = named.allElementsBoundByIndex.last(where: \.isHittable)
        XCTAssertNotNil(row)
        row?.tap()

        XCTAssertTrue(app.staticTexts["SUPERSET A"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "SUPERSET A").count, 2)
        // The one that was chosen came to sit under the one it was chosen for.
        let squats = app.buttons["Goblet Squats"].frame.minY
        let rows = app.buttons["Bent-Over Rows"].frame.minY
        let press = app.buttons["Dumbbell Floor Press"].frame.minY
        XCTAssertGreaterThan(rows, squats)
        XCTAssertGreaterThan(press, rows)

        app.buttons["Options for Goblet Squats"].tap()
        XCTAssertFalse(app.buttons["Add to superset"].exists)
        app.buttons["Remove from superset"].tap()
        XCTAssertFalse(app.staticTexts["SUPERSET A"].waitForExistence(timeout: 2))
    }

    // Ticking a set is saying it is over, so the rest starts there, and it
    // leaves the moment it is skipped.
    @MainActor
    func testTickingASetStartsTheRestAndSkippingEndsIt() {
        openPlan()
        app.button(containing: "Full Body Strength, Not started").tap()
        XCTAssertTrue(app.staticTexts["FULL BODY STRENGTH"].waitForExistence(timeout: 5))

        let tick = app.ticks("Set complete", done: false).firstMatch
        tick.swipeUpUntilHittable(in: app)
        tick.tap()

        let rest = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "^Rest, [0-9]+:[0-9]{2} left$")
        ).firstMatch
        XCTAssertTrue(rest.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Add 15 seconds of rest"].exists)
        XCTAssertTrue(app.buttons["Take 15 seconds off the rest"].exists)
        app.buttons["Skip the rest"].tap()
        XCTAssertFalse(rest.waitForExistence(timeout: 2))
    }

    // MARK: - A movement of your own

    // What was being searched for goes to the form as the name, and what is
    // made comes back ticked, ready to add.
    @MainActor
    func testAMovementOfYourOwnIsMadeFromThePickerAndAddedToTheWorkout() {
        openPlan()
        openEditor()
        app.swipeUp(velocity: .fast)
        app.swipeUp(velocity: .fast)
        app.swipeUp(velocity: .fast)
        app.buttons["ADD EXERCISE"].tap()
        XCTAssertTrue(app.staticTexts["ADD EXERCISES"].waitForExistence(timeout: 5))

        let search = app.textFields["Search exercises"]
        search.tap()
        search.typeText("Sandbag toss")
        XCTAssertTrue(app.text(containing: "No exercise matches that").waitForExistence(timeout: 3))
        app.buttons["Create your own exercise"].tap()

        XCTAssertTrue(app.staticTexts["NEW EXERCISE"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["CREATE EXERCISE"].isEnabled)
        for answer in ["Barbell", "Glutes", "Weight and reps"] {
            let chip = app.buttons[answer].firstMatch
            chip.swipeUpUntilHittable(in: app)
            chip.tap()
        }
        app.buttons["CREATE EXERCISE"].tap()

        // The search was focused on the way out. Coming back, the keyboard
        // must not be over the button that adds what was just made.
        XCTAssertTrue(app.buttons["ADD 1 EXERCISE"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.keyboards.count, 0)
        XCTAssertTrue(app.buttons["ADD 1 EXERCISE"].isHittable)
        app.buttons["ADD 1 EXERCISE"].tap()
        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.text(containing: "7 Exercises").exists)
        app.buttons["Sandbag toss"].swipeUpUntilHittable(in: app)
        XCTAssertTrue(app.buttons["Sandbag toss"].exists)
    }

    // MARK: - Skipping the written week

    // Someone who already knows what they train starts from an empty week,
    // and nothing is generated on the way there.
    @MainActor
    func testSkippingTheWrittenWeekOpensAnEmptyWeekOfYourOwn() {
        app = .launched(startingAt: "review", arguments: ["-proLocked"])
        XCTAssertTrue(app.staticTexts["YOUR FITNESS PROFILE"].waitForExistence(timeout: 20))

        app.scrollUntilHittable(app.buttons["I'll build my own week"])
        app.buttons["I'll build my own week"].tap()

        XCTAssertTrue(app.staticTexts["No workouts this week yet"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Generating your workout plan"].exists)
        XCTAssertTrue(app.buttons["ADD A WORKOUT"].exists)
    }
}

private extension XCUIElement {
    // A long form scrolls, and an element below the fold exists without being
    // somewhere a tap can land.
    @MainActor
    func swipeUpUntilHittable(in app: XCUIApplication, attempts: Int = 8) {
        var remaining = attempts
        while !(exists && isHittable) && remaining > 0 {
            app.swipeUp()
            remaining -= 1
        }
    }
}
