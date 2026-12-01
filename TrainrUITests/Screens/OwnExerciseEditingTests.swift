import XCTest

// One of the client's own, changed after it was made, end to end: from the
// workout, to its page, to the form it was made with, and back, with the
// change in the workout that has it.
final class OwnExerciseEditingTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func openEditor() {
        app = .launched(.freshWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Options for Full Body Strength"].tap()
        app.buttons["Edit workout"].tap()
        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))
    }

    // Made from the picker and added to the workout open in the editor.
    @MainActor
    private func makeAndAddSandbagToss() {
        let add = app.buttons["ADD EXERCISE"]
        app.scrollUntilHittable(add)
        add.tap()
        XCTAssertTrue(app.staticTexts["ADD EXERCISES"].waitForExistence(timeout: 5))
        let search = app.textFields["Search exercises"]
        search.tap()
        search.typeText("Sandbag toss")
        app.buttons["Create your own exercise"].tap()
        XCTAssertTrue(app.staticTexts["NEW EXERCISE"].waitForExistence(timeout: 5))
        for answer in ["Barbell", "Glutes", "Weight and reps"] {
            let chip = app.buttons[answer].firstMatch
            app.scrollUntilHittable(chip)
            chip.tap()
        }
        app.buttons["CREATE EXERCISE"].tap()
        XCTAssertTrue(app.buttons["ADD 1 EXERCISE"].waitForExistence(timeout: 5))
        app.buttons["ADD 1 EXERCISE"].tap()
        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))
    }

    // From the workout's row to its page, and from there to the form.
    @MainActor
    private func openTheForm(for name: String) {
        let row = app.buttons[name].firstMatch
        app.scrollUntilHittable(row)
        row.tap()
        XCTAssertTrue(app.staticTexts[name.uppercased()].waitForExistence(timeout: 5))
        let edit = app.buttons["EDIT EXERCISE"]
        app.scrollUntilHittable(edit)
        edit.tap()
        XCTAssertTrue(app.staticTexts["EDIT EXERCISE"].waitForExistence(timeout: 5))
    }

    // The name is the form's one text field, found as that rather than by
    // what it says, which is about to change.
    @MainActor
    private func rename(_ old: String, to new: String) {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, old)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2))
        field.typeText(new)
        XCTAssertEqual(field.value as? String, new)
    }

    // Only in the workout being edited, nothing about it is written down yet:
    // every answer can change, and counted another way its sets are made
    // again for the new answer.
    @MainActor
    func testOneJustAddedCanBeRenamedAndCountedAnotherWay() {
        openEditor()
        makeAndAddSandbagToss()
        openTheForm(for: "Sandbag toss")

        XCTAssertFalse(app.text(containing: "It's in your workouts").exists)
        rename("Sandbag toss", to: "Sandbag throw")
        let time = app.buttons["Time"].firstMatch
        app.scrollUntilHittable(time)
        time.tap()
        app.buttons["SAVE CHANGES"].tap()

        // Back on its page, under its new name, and in the workout too, now
        // counted in time.
        XCTAssertTrue(app.staticTexts["SANDBAG THROW"].waitForExistence(timeout: 5))
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))
        let renamed = app.buttons["Sandbag throw"].firstMatch
        app.scrollUntilHittable(renamed)
        XCTAssertTrue(renamed.exists)
        XCTAssertFalse(app.buttons["Sandbag toss"].exists)
        let timed = app.textFields.matching(NSPredicate(format: "label BEGINSWITH %@", "Set 3 time"))
        XCTAssertGreaterThan(timed.count, 1)
    }

    // Saved into a workout, how a set of it is counted is held, and the form
    // says why; the name still changes, everywhere, and is no change to the
    // workout open in the editor.
    @MainActor
    func testOneInASavedWorkoutIsRenamedEverywhereAndKeepsHowItIsCounted() {
        openEditor()
        makeAndAddSandbagToss()
        app.buttons["SAVE WORKOUT"].tap()
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 5))

        app.buttons["Options for Full Body Strength"].tap()
        app.buttons["Edit workout"].tap()
        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))
        openTheForm(for: "Sandbag toss")

        rename("Sandbag toss", to: "Sandbag throw")
        let why = app.text(containing: "It's in your workouts")
        app.scrollUntilHittable(why)
        XCTAssertTrue(why.exists)
        XCTAssertFalse(app.buttons["Time"].firstMatch.isEnabled)
        app.buttons["SAVE CHANGES"].tap()

        XCTAssertTrue(app.staticTexts["SANDBAG THROW"].waitForExistence(timeout: 5))
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))

        // A rename made on its page is not a change to this workout to ask
        // about: closing just closes, and the workout is stored with it.
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.buttons["Options for Full Body Strength"].tap()
        app.buttons["Edit workout"].tap()
        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))
        let stored = app.buttons["Sandbag throw"].firstMatch
        app.scrollUntilHittable(stored)
        XCTAssertTrue(stored.exists)
    }
}
