import XCTest

// Every way to reach a generation, walked as a non-subscriber. A route that
// forgets the gate gives a paid week away, so each one is named here rather
// than trusted to a single check in the navigation code.
final class PaywallGateTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launchedSpent(_ fixture: Fixture) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-inMemoryStore", "-splashSeconds", "0",
            "-seedFixture", fixture.rawValue, "-freeGenerationUsed", "-proLocked"
        ]
        app.launch()
        return app
    }

    // Two steps now: the prompt names the limit where the tap happened, and only
    // Continue opens the paywall. Both are asserted, because a prompt that leads
    // nowhere would otherwise look like a pass.
    @MainActor
    private func assertPromptThenPaywall() {
        XCTAssertTrue(app.staticTexts["Upgrade to Trainr Pro"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Generating your workout plan"].exists)
        app.buttons["CONTINUE"].tap()
        XCTAssertTrue(app.staticTexts["Unlock every week"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func assertNoPrompt() {
        XCTAssertFalse(app.staticTexts["Upgrade to Trainr Pro"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testGenerateNextWeekAsksForPro() {
        app = launchedSpent(.finishedWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["GENERATE NEXT WEEK"].tap()
        assertPromptThenPaywall()
    }

    @MainActor
    func testRegenerateThisWeekAsksForPro() {
        app = launchedSpent(.midWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Workout plan options"].tap()
        app.buttons["Generate this week again"].tap()
        XCTAssertFalse(app.staticTexts["Generate this week again?"].exists)
        assertPromptThenPaywall()
    }

    // The same week reached from Weekly Progress is a second route to the same
    // generation, so it is walked rather than assumed to share the home gate.
    @MainActor
    func testRegeneratingTheCurrentWeekFromProgressAsksForPro() {
        app = launchedSpent(.midWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Track Weekly Progress \u{2192}"].tap()
        XCTAssertTrue(app.staticTexts["WEEKLY PROGRESS"].waitForExistence(timeout: 5))
        app.button(startingWith: "Week 1").tap()
        app.buttons["Workout plan options"].tap()
        app.buttons["Generate this week again"].tap()
        XCTAssertFalse(app.staticTexts["Generate this week again?"].exists)
        assertPromptThenPaywall()
    }

    // The worst of them: the alert said every week and everything logged would
    // be erased, and the gate only spoke after the whole profile was walked.
    @MainActor
    func testStartingANewPlanAsksForProBeforeThreateningToEraseAnything() {
        app = launchedSpent(.midWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Workout plan options"].tap()
        app.buttons["Start a new workout plan"].tap()

        XCTAssertFalse(app.staticTexts["Start a new workout plan?"].exists)
        assertPromptThenPaywall()
    }

    // Deleting every week must not hand the free generation back.
    @MainActor
    func testCreatingAPlanFromTheEmptyStateAsksForPro() {
        app = launchedSpent(.noPlan)
        XCTAssertTrue(app.buttons["CREATE MY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["CREATE MY WORKOUT PLAN"].tap()
        XCTAssertTrue(app.staticTexts["YOUR FITNESS PROFILE"].waitForExistence(timeout: 15))
        app.scrollUntilHittable(app.buttons["GENERATE MY WORKOUT PLAN"])
        app.buttons["GENERATE MY WORKOUT PLAN"].tap()
        assertPromptThenPaywall()
    }

    // Updating the profile writes no plan, so it must stay free.
    @MainActor
    func testUpdatingTheProfileStaysFree() {
        app = launchedSpent(.midWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Profile and app"].tap()
        app.buttons["Update profile"].tap()
        XCTAssertTrue(app.staticTexts["YOUR FITNESS PROFILE"].waitForExistence(timeout: 15))
        assertNoPrompt()
    }

    // Once gated, now deliberately not: a copy carries the same movements and
    // targets with nothing progressed, so it is handed to anyone who asks. This
    // asserts the open door rather than leaving the case untested.
    @MainActor
    func testRepeatingAWeekIsNeverAsked() {
        app = launchedSpent(.finishedWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Workout plan options"].tap()
        app.buttons["Repeat this week"].tap()
        assertNoPrompt()
    }

    // Shaping the week by hand is free, and stays free once the free week is
    // spent. Each door into it is walked below, so a gate hung on one of them
    // later fails by name.
    @MainActor
    func testEditingAndSavingAWorkoutIsNeverAsked() {
        app = launchedSpent(.freshWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Options for Full Body Strength"].tap()
        app.buttons["Edit workout"].tap()
        XCTAssertTrue(app.staticTexts["EDIT WORKOUT"].waitForExistence(timeout: 5))
        assertNoPrompt()

        app.buttons["Options for Goblet Squats"].tap()
        app.buttons["Remove"].tap()
        app.buttons["SAVE WORKOUT"].tap()

        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Options for Full Body Strength"].waitForExistence(timeout: 5))
        assertNoPrompt()
    }

    @MainActor
    func testAddingAWorkoutIsNeverAsked() {
        app = launchedSpent(.freshWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.swipeUp(velocity: .fast)
        app.buttons["ADD A WORKOUT"].tap()
        XCTAssertTrue(app.staticTexts["Which day?"].waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", Self.weekday(daysFromToday: 1)))
            .firstMatch.tap()

        XCTAssertTrue(app.staticTexts["NEW WORKOUT"].waitForExistence(timeout: 5))
        assertNoPrompt()
    }

    @MainActor
    func testDuplicatingAWorkoutIsNeverAsked() {
        app = launchedSpent(.freshWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Options for Full Body Strength"].tap()
        app.buttons["Duplicate"].tap()
        let tomorrow = Self.weekday(daysFromToday: 1)
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", tomorrow)).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        day.tap()

        let copy = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "\(tomorrow), Full Body Strength, Not started")
        ).firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        assertNoPrompt()
    }

    @MainActor
    func testDeletingAWorkoutIsNeverAsked() {
        app = launchedSpent(.freshWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Options for Lower Body Power"].tap()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.alerts["Delete this workout?"].waitForExistence(timeout: 3))
        app.alerts.buttons["Delete workout"].tap()

        XCTAssertFalse(app.buttons["Options for Lower Body Power"].waitForExistence(timeout: 3))
        assertNoPrompt()
    }

    @MainActor
    func testClearingTheWeekToBuildTheirOwnIsNeverAsked() {
        app = launchedSpent(.freshWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Workout plan options"].tap()
        app.buttons["Build my own week"].tap()
        XCTAssertTrue(app.alerts["Build your own week?"].waitForExistence(timeout: 3))
        app.alerts.buttons["Clear and build"].tap()

        XCTAssertTrue(app.staticTexts["No workouts this week yet"].waitForExistence(timeout: 5))
        assertNoPrompt()
    }

    // The free way on from a week that is over: an empty one of their own.
    @MainActor
    func testStartingAnOwnWeekAfterAFinishedOneIsNeverAsked() {
        app = launchedSpent(.finishedWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Workout plan options"].tap()
        app.buttons["Build my own week"].tap()

        XCTAssertTrue(app.staticTexts["No workouts this week yet"].waitForExistence(timeout: 10))
        assertNoPrompt()
    }

    // And from having no plan at all, where the only other way on is a week
    // the app writes.
    @MainActor
    func testStartingAnOwnWeekWithNoPlanIsNeverAsked() {
        app = launchedSpent(.noPlan)
        XCTAssertTrue(app.buttons["CREATE MY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Build my own week"].tap()

        XCTAssertTrue(app.staticTexts["No workouts this week yet"].waitForExistence(timeout: 10))
        assertNoPrompt()
    }

    // The name of the weekday a number of days from today, as the app writes it.
    private static func weekday(daysFromToday offset: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "EEEE"
        return formatter.string(from: Date().addingTimeInterval(Double(offset) * 86_400))
    }

    // The profile menu is the only way in for someone who has not hit the limit,
    // and the only way back for someone who has already paid.
    @MainActor
    func testTheProfileMenuOpensTheOffer() {
        app = launchedSpent(.midWeek)
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Profile and app"].tap()
        app.buttons["Trainr Pro"].tap()
        // Straight to the offer: nothing was reached for, so there is no limit
        // to explain first.
        XCTAssertTrue(app.staticTexts["Unlock every week"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Upgrade to Trainr Pro"].exists)
    }

    // Without this a subscriber who reinstalls has nowhere to restore from: the
    // paywall closes itself once the entitlement lands.
    @MainActor
    func testTheProfileMenuShowsTheSubscriptionToASubscriber() {
        app = XCUIApplication()
        app.launchArguments = [
            "-inMemoryStore", "-splashSeconds", "0",
            "-seedFixture", Fixture.midWeek.rawValue, "-proUnlocked"
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["Profile and app"].tap()
        app.buttons["Trainr Pro"].tap()
        XCTAssertTrue(app.staticTexts["Pro is active"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Restore purchase"].exists)
        XCTAssertFalse(app.staticTexts["Unlock every week"].exists)
    }

    // A tap in the gap before the store answers: a subscriber reads as not Pro
    // for the whole of it, so letting it through gives a week away and asking
    // for money asks someone to buy what they may already own.
    @MainActor
    func testATapBeforeTheStoreHasAnsweredIsToldToTryAgain() {
        app = XCUIApplication()
        app.launchArguments = [
            "-inMemoryStore", "-splashSeconds", "0",
            "-seedFixture", Fixture.finishedWeek.rawValue, "-freeGenerationUsed",
            "-entitlementNeverAnswers"
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["YOUR WEEKLY WORKOUT PLAN"].waitForExistence(timeout: 20))
        app.buttons["GENERATE NEXT WEEK"].tap()
        XCTAssertTrue(
            app.staticTexts["Your subscription is still being checked. Try that again in a moment."]
                .waitForExistence(timeout: 10)
        )
        XCTAssertFalse(app.staticTexts["Upgrade to Trainr Pro"].exists)
        XCTAssertFalse(app.staticTexts["Generating your workout plan"].exists)
    }

    // The adjustment gate is reached through its own flow and answers where the
    // recommendation is sold, a step away from the screen that asks for it, so
    // the wait it now returns is walked rather than read off the unit test.
    @MainActor
    func testAnAdjustmentBeforeTheStoreHasAnsweredIsToldToTryAgain() {
        app = .launched(.longDay, arguments: ["-entitlementNeverAnswers"])
        app.openAdjustTime()
        let minutes = app.textFields["Other"]
        minutes.tap()
        minutes.typeText("35")
        app.buttons["SHOW RECOMMENDATION"].tap()

        XCTAssertTrue(
            app.staticTexts["Your subscription is still being checked. Try that again in a moment."]
                .waitForExistence(timeout: 10)
        )
        XCTAssertFalse(app.staticTexts["A shorter workout for today"].exists)
        XCTAssertFalse(app.staticTexts["Upgrade to Trainr Pro"].exists)
    }

    // The very first plan is the free one, so a fresh install must not be asked.
    @MainActor
    func testTheFirstPlanIsNotAskedToPay() {
        app = .launched(startingAt: "review")
        XCTAssertTrue(app.staticTexts["YOUR FITNESS PROFILE"].waitForExistence(timeout: 20))
        app.tapGenerate()
        assertNoPrompt()
    }
}
