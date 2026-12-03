import XCTest

final class RoutineDetailScreenTests: XCTestCase {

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

    @MainActor
    private func openFinishedDay() {
        app = .launched(.midWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Full Body Strength").tap()
        XCTAssertTrue(app.staticTexts["FULL BODY STRENGTH"].waitForExistence(timeout: 5))
    }

    // Anything on screen whose spoken label starts this way: the figures in the
    // strip are read as one element each, label and value together.
    @MainActor
    private func spoken(_ prefix: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    @MainActor
    private func tickTheFirstSet() {
        let tick = app.ticks("Set complete", done: false).firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 5))
        app.scrollUntilHittable(tick)
        tick.tap()
        XCTAssertTrue(app.ticks("Set complete", done: true).firstMatch.waitForExistence(timeout: 3))
    }

    @MainActor
    private func openFinish() {
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()
        XCTAssertTrue(app.text(containing: "ticked").waitForExistence(timeout: 3))
    }

    // MARK: - What the screen is made of

    // How long, how much and how many, under the day's name, before anything
    // is done; and how long each movement rests, before its first set.
    @MainActor
    func testShowsTheStatsTheRestsAndAWayToFinish() {
        openUnstartedDay()

        XCTAssertTrue(spoken("Duration, ").exists)
        XCTAssertTrue(spoken("Volume, 0 ").exists)
        XCTAssertTrue(spoken("Sets, 0").exists)
        XCTAssertTrue(app.buttons["Finish"].exists)
        let rests = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Rest between sets: "))
        XCTAssertEqual(rests.count, 4)
    }

    // Nothing is started by hand: the only countdown is the rest a tick starts.
    @MainActor
    func testListsEveryMovementAndOffersNoTimer() {
        openUnstartedDay()

        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "More for ")).count, 4)
        XCTAssertFalse(app.buttons["Start timer"].exists)
        XCTAssertFalse(app.ticks("Exercise complete", done: false).firstMatch.exists)
    }

    // Holds are ticked like any other set, so a day of them offers no timer
    // either, and ticking one starts its rest.
    @MainActor
    func testATimedSetIsTickedAndStartsItsRest() {
        app = .launched(.midWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Cardio & Core").tap()
        XCTAssertTrue(app.staticTexts["CARDIO & CORE"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Start timer"].exists)

        tickTheFirstSet()

        XCTAssertTrue(app.buttons["Skip the rest"].waitForExistence(timeout: 3))
        XCTAssertTrue(spoken("Workout time: ").exists)
    }

    // The first set of the fresh week's first day is 20 kg for 12, so ticking
    // it lifts 240 kg; a ticked row's tick is also how it opens again.
    @MainActor
    func testTickingASetCountsItAndUntickingTakesItBack() {
        app = .launched(.freshWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Full Body Strength").tap()
        XCTAssertTrue(app.staticTexts["FULL BODY STRENGTH"].waitForExistence(timeout: 5))

        tickTheFirstSet()

        XCTAssertTrue(spoken("Sets, 1").waitForExistence(timeout: 3))
        XCTAssertTrue(spoken("Volume, 240 kg").exists)

        app.ticks("Set complete", done: true).firstMatch.tap()
        XCTAssertTrue(spoken("Sets, 0").waitForExistence(timeout: 3))
        XCTAssertTrue(spoken("Volume, 0 kg").exists)
    }

    @MainActor
    func testAddingASetAppendsARow() {
        openUnstartedDay()
        let setTicks = app.ticks("Set complete", done: false)
        let before = setTicks.count

        app.buttons["Add set"].firstMatch.tap()

        XCTAssertEqual(setTicks.count, before + 1)
    }

    // MARK: - A movement's own page

    // The muscles, the steps and the video are the page's: the workout keeps
    // only the sets.
    @MainActor
    func testTheNameOpensTheMovementsPageAndCloseComesBack() {
        openUnstartedDay()
        XCTAssertFalse(app.text(containing: "Primary: ").exists)

        app.buttons["Jump Squats"].tap()

        XCTAssertTrue(app.buttons["How to"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["History"].exists)
        XCTAssertTrue(app.text(containing: "Primary: ").exists)
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["LOWER BODY POWER"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTheMenuOffersHowToPerformAndAnAlternative() {
        openUnstartedDay()

        app.buttons["More for Jump Squats"].tap()

        XCTAssertTrue(app.buttons["Need an alternative?"].waitForExistence(timeout: 3))
        app.buttons["How to perform"].tap()
        XCTAssertTrue(app.buttons["How to"].waitForExistence(timeout: 5))
    }

    // MARK: - Finishing

    @MainActor
    func testFinishingAsPrescribedFinishesTheDay() {
        openUnstartedDay()

        app.finishAsPrescribed()

        XCTAssertTrue(app.staticTexts["DAY 3 COMPLETED"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["VIEW WEEKLY PROGRESS"].exists)
        XCTAssertTrue(app.buttons["BACK TO MY WORKOUT PLAN"].exists)
    }

    @MainActor
    func testFinishWithSetsLeftAsksBothWays() {
        openUnstartedDay()
        tickTheFirstSet()

        openFinish()

        XCTAssertTrue(app.buttons["Log them as prescribed"].exists)
        XCTAssertTrue(app.buttons["Save only what I ticked"].exists)
    }

    @MainActor
    func testAFinishedWorkoutOffersDiscardAndNoFinish() {
        openFinishedDay()
        let discard = app.buttons["Discard workout"]
        app.scrollUntilHittable(discard)

        XCTAssertTrue(discard.exists)
        XCTAssertFalse(app.buttons["Finish"].exists)
    }

    @MainActor
    func testDiscardingAsksFirstAndCancellingKeepsItFinished() {
        openFinishedDay()
        let discard = app.buttons["Discard workout"]
        app.scrollUntilHittable(discard)
        discard.tap()

        XCTAssertTrue(app.staticTexts["Discard this workout?"].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Discard workout"].exists)
    }

    @MainActor
    func testDiscardingClearsTheDayAndBringsFinishBack() {
        openFinishedDay()
        let discard = app.buttons["Discard workout"]
        app.scrollUntilHittable(discard)
        discard.tap()
        app.buttons["Discard"].tap()

        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.ticks("Set complete", done: true).firstMatch.exists)
        XCTAssertFalse(app.buttons["Discard workout"].exists)
    }

    // The whole partial finish, because what it is for is what the plan and the
    // reopened day say afterwards. Nothing was ticked, so the card says the day
    // was skipped rather than crediting it. The screen's own banner still says
    // finished early, because it names the count alongside and is describing
    // how the session ended.
    @MainActor
    func testSavingWithNothingTickedReadsSkipped() {
        openUnstartedDay()
        openFinish()
        app.buttons["Save only what I ticked"].tap()

        XCTAssertTrue(app.staticTexts["Workout saved"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.text(containing: "0 of 4 exercises").exists)
        app.buttons["DONE"].tap()

        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.button(containing: "Skipped").exists)
        XCTAssertFalse(app.button(containing: "Finished early").exists)

        app.button(containing: "Lower Body Power").tap()

        XCTAssertTrue(app.staticTexts["LOWER BODY POWER"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.text(containing: "Finished early").exists)
        XCTAssertTrue(app.button(containing: "Adjust today").exists)
        XCTAssertTrue(app.buttons["Finish"].exists)
        XCTAssertFalse(app.buttons["Discard workout"].exists)
    }

    // Finishing early closes nothing for good: the day still offers its
    // changes, and discarding it takes the early finish off the plan.
    @MainActor
    func testADayFinishedEarlyCanBeDiscardedAndIsOpenAgain() {
        openUnstartedDay()
        tickTheFirstSet()
        openFinish()
        app.buttons["Save only what I ticked"].tap()
        XCTAssertTrue(app.staticTexts["Workout saved"].waitForExistence(timeout: 5))
        app.buttons["DONE"].tap()
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.button(containing: "Finished early").exists)

        app.button(containing: "Lower Body Power").tap()

        XCTAssertTrue(app.staticTexts["LOWER BODY POWER"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.text(containing: "Finished early").exists)
        XCTAssertTrue(app.button(containing: "Adjust today").exists)
        XCTAssertTrue(app.buttons["Finish"].exists)
        let discard = app.buttons["Discard workout"]
        app.scrollUntilHittable(discard)
        discard.tap()
        app.buttons["Discard"].tap()

        XCTAssertFalse(app.text(containing: "Finished early").waitForExistence(timeout: 3))
        XCTAssertFalse(app.ticks("Set complete", done: true).firstMatch.exists)

        app.buttons["Back"].tap()

        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.button(containing: "Finished early").exists)
    }

    // MARK: - Adjust today

    @MainActor
    func testTheAdjustSheetOffersEveryReasonAndAWayOut() {
        openUnstartedDay()
        let adjust = app.button(containing: "Adjust today")
        app.scrollUntilHittable(adjust)
        adjust.tap()

        XCTAssertTrue(app.staticTexts["What would help today?"].waitForExistence(timeout: 3))
        for reason in [
            "I have less time", "Equipment is unavailable", "Show me how",
            "Something hurts", "Something else"
        ] {
            XCTAssertTrue(app.button(containing: reason).exists, reason)
        }

        app.buttons["Keep today's plan"].tap()

        XCTAssertFalse(app.staticTexts["What would help today?"].waitForExistence(timeout: 2))
    }

    // Pain asks nothing and offers nothing in exchange: no policy, no gate.
    @MainActor
    func testSomethingHurtsLeadsStraightToThePauseScreen() {
        openUnstartedDay()
        let adjust = app.button(containing: "Adjust today")
        app.scrollUntilHittable(adjust)
        adjust.tap()
        XCTAssertTrue(app.staticTexts["What would help today?"].waitForExistence(timeout: 3))

        app.button(containing: "Something hurts").tap()

        XCTAssertTrue(app.staticTexts["Pause this exercise"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["SAVE WHAT I'VE DONE AND STOP"].exists)

        app.buttons["Return to workout"].tap()

        XCTAssertTrue(app.staticTexts["LOWER BODY POWER"].waitForExistence(timeout: 5))
    }

    // Backing out has to take the draft with it, or the flow never opens again.
    @MainActor
    func testAdjustTodayOpensAgainAfterBackingOutOfAStep() {
        openUnstartedDay()
        let adjust = app.button(containing: "Adjust today")
        app.scrollUntilHittable(adjust)
        adjust.tap()
        XCTAssertTrue(app.staticTexts["What would help today?"].waitForExistence(timeout: 3))
        app.button(containing: "I have less time").tap()
        XCTAssertTrue(app.staticTexts["How much time do you have?"].waitForExistence(timeout: 5))

        app.buttons["Back"].tap()
        app.scrollUntilHittable(adjust)
        adjust.tap()
        XCTAssertTrue(app.staticTexts["What would help today?"].waitForExistence(timeout: 3))
        app.button(containing: "I have less time").tap()

        XCTAssertTrue(app.staticTexts["How much time do you have?"].waitForExistence(timeout: 5))
    }

    // The chooser is skipped, so the screen has to say which exercise is being swapped.
    @MainActor
    func testAnAlternativeAskedFromAnExerciseMenuNamesIt() {
        openUnstartedDay()
        app.buttons["More for Jump Squats"].tap()
        app.buttons["Need an alternative?"].tap()

        XCTAssertTrue(app.staticTexts["Which exercise and what's available?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Jump Squats"].exists)
        XCTAssertFalse(app.staticTexts["Which exercise?"].exists)
        XCTAssertFalse(app.buttons["Walking Lunges"].exists)
    }

    // The whole slice end to end, because what it is for is what the day says
    // afterwards.
    @MainActor
    func testShorteningTodayAppliesTheChangeAndCanBeUndone() {
        openUnstartedDay()
        let adjust = app.button(containing: "Adjust today")
        app.scrollUntilHittable(adjust)
        adjust.tap()
        XCTAssertTrue(app.staticTexts["What would help today?"].waitForExistence(timeout: 3))

        app.button(containing: "I have less time").tap()
        XCTAssertTrue(app.staticTexts["How much time do you have?"].waitForExistence(timeout: 5))

        let presets = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]+ min$"))
        XCTAssertTrue(presets.firstMatch.waitForExistence(timeout: 3))
        presets.element(boundBy: 0).tap()

        app.buttons["SHOW RECOMMENDATION"].tap()

        XCTAssertTrue(app.staticTexts["A shorter workout for today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Today only"].exists)
        let changes = app.button(containing: "See exact changes")
        app.scrollUntilHittable(changes)
        changes.tap()
        XCTAssertTrue(app.text(containing: "Other exercises and planned rests").waitForExistence(timeout: 3))

        let apply = app.buttons["USE THIS WORKOUT"]
        app.scrollUntilHittable(apply)
        apply.tap()

        XCTAssertTrue(app.staticTexts["LOWER BODY POWER"].waitForExistence(timeout: 5))
        let banner = app.staticTexts["Adjusted for today"]
        app.scrollUntilHittable(banner)
        XCTAssertTrue(banner.exists)

        app.buttons["Undo adjustment"].tap()

        XCTAssertFalse(app.staticTexts["Adjusted for today"].waitForExistence(timeout: 3))
    }

    // Every day of this week is behind us, so the screen is the record of one.
    @MainActor
    private func openRecordedDay() {
        app = .launched(.weekGoneBy)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.button(containing: "Cardio & Core").tap()
        XCTAssertTrue(app.staticTexts["CARDIO & CORE"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testARecordOffersNothingThatWrites() {
        openRecordedDay()

        for label in [
            "Add set", "Delete set", "Start timer", "Finish", "Discard workout", "Undo adjustment"
        ] {
            XCTAssertFalse(app.buttons[label].exists, label)
        }
        // A tick is a toggle, so it answers to switches rather than buttons.
        XCTAssertFalse(app.switches["Set complete"].exists)
        XCTAssertFalse(app.button(containing: "Adjust today").exists)
        XCTAssertFalse(app.button(startingWith: "Rest between sets: ").exists)
        XCTAssertEqual(app.textFields.count, 0)

        let more = app.button(startingWith: "More for ")
        more.tap()
        XCTAssertTrue(app.buttons["How to perform"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Need an alternative?"].exists)
    }

    @MainActor
    func testARecordShowsWhatWasLoggedAndHowTheWorkIsDone() {
        openRecordedDay()

        XCTAssertTrue(app.staticTexts["5:00"].exists)
        XCTAssertTrue(app.images["Completed"].exists)
        XCTAssertTrue(app.images["Not completed"].exists)

        app.button(startingWith: "More for ").tap()
        app.buttons["How to perform"].tap()
        XCTAssertTrue(app.buttons["How to"].waitForExistence(timeout: 5))
    }
}
