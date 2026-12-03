import Foundation
import Testing
@testable import Trainr

@MainActor
@Suite("Onboarding model")
struct OnboardingModelTests {

    private struct RefusingGenerator: PlanGenerator {
        func generate(_ request: PlanRequest) async -> PlanGenerationResult { .failed }
    }

    // What the week cost, counted where the app spends the free generation.
    private final class Charges {
        private(set) var count = 0
        func record() { count += 1 }
    }

    private func dependencies(_ generator: any PlanGenerator = WeekPlanGenerator()) throws -> AppDependencies {
        AppDependencies(
            store: TrainingStore(container: try TrainingStore.container(inMemory: true)),
            planGenerator: generator,
            breadcrumbs: NoBreadcrumbs()
        )
    }

    private func answerEverything(_ model: OnboardingModel, liftingUnits: UnitSystem? = .metric) {
        model.updateBasicInfo(firstName: "Alex", age: 30, gender: .male, experience: .beginner)
        model.updateBodyMetrics(height: 175, weight: 72, units: .imperial)
        model.updateFitnessGoal(.muscleGain)
        model.updateWorkoutSetup(
            equipment: [.dumbbell], liftingUnits: liftingUnits,
            daysPerWeek: 3, duration: 45
        )
        model.updateLimitations(injuries: [.lowerBack])
    }

    private func settle(_ model: OnboardingModel) async {
        for _ in 0..<100 where model.isLoading || (!model.isCompleted && model.generationFailure == nil) {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test("Starts blank and idle, answering no step yet")
    func initialState() throws {
        let model = OnboardingModel(dependencies: try dependencies())
        #expect(model.profile.firstName.isEmpty)
        #expect(model.profile.age == 0)
        #expect(!model.isLoading)
        #expect(!model.isCompleted)
        #expect(model.filled(for: .basicInfo, editing: false) == nil)
        #expect(model.filled(for: .basicInfo, editing: true) != nil)
    }

    @Test("Each step writes only its own answers")
    func stepsWriteTheirOwnFields() throws {
        let model = OnboardingModel(dependencies: try dependencies())
        answerEverything(model)

        #expect(model.profile.firstName == "Alex")
        #expect(model.profile.age == 30)
        #expect(model.profile.gender == .male)
        #expect(model.profile.experienceLevel == .beginner)
        #expect(model.profile.height == 175)
        #expect(model.profile.weight == 72)
        #expect(model.profile.fitnessGoal == .muscleGain)
        #expect(model.profile.availableEquipment == [.dumbbell])
        #expect(model.profile.workoutDaysPerWeek == 3)
        #expect(model.profile.workoutDuration == 45)
        #expect(model.profile.injuries == [.lowerBack])
        #expect(model.filled(for: .setup, editing: false) != nil)
    }

    // Eight movements of muscle gain do not honestly fill an hour and a half,
    // and the screen that asks for the length is told what the sessions will
    // really come to rather than quietly handing over two thirds of one.
    @Test("A session length the split cannot fill is reported at what it will come to")
    func aSessionLengthTheSplitCannotFillIsReportedAtWhatItWillComeTo() async throws {
        let model = OnboardingModel(dependencies: try dependencies())
        model.updateFitnessGoal(.muscleGain)

        let longest = await model.longestSessionMinutes(
            equipment: [Equipment.none], daysPerWeek: 3, duration: 90)

        #expect(longest > 0)
        #expect(longest < 90)
    }

    @Test("The answer a day can fill is reported back unchanged")
    func theAnswerADayCanFillIsReportedBackUnchanged() async throws {
        let model = OnboardingModel(dependencies: try dependencies())
        model.updateFitnessGoal(.muscleGain)

        let longest = await model.longestSessionMinutes(
            equipment: [.barbell, .dumbbell], daysPerWeek: 3, duration: 45)

        #expect(longest >= 45 * 9 / 10)
    }

    @Test("Body units and lifting units are kept apart")
    func unitsAreSeparate() throws {
        let model = OnboardingModel(dependencies: try dependencies())
        answerEverything(model, liftingUnits: .metric)
        #expect(model.profile.bodyUnitSystem == .imperial)
        #expect(model.profile.liftingUnitSystem == .metric)
        #expect(model.profile.weightUnits == .metric)
    }

    @Test("Without loaded equipment the sets follow the body units")
    func weightsFallBackToBodyUnits() throws {
        let model = OnboardingModel(dependencies: try dependencies())
        answerEverything(model, liftingUnits: nil)
        #expect(model.profile.liftingUnitSystem == nil)
        #expect(model.profile.weightUnits == .imperial)
    }

    @Test("Limitations leave the goal alone")
    func limitationsLeaveGoalAlone() throws {
        let model = OnboardingModel(dependencies: try dependencies())
        model.updateFitnessGoal(.endurance)
        model.updateLimitations(injuries: [])
        #expect(model.profile.fitnessGoal == .endurance)
    }

    @Test("A successful save stores the user and a plan against them, and says so")
    func successStoresUserAndPlan() async throws {
        let deps = try dependencies()
        let model = OnboardingModel(dependencies: deps)
        answerEverything(model)
        var called = false

        model.saveUserProfile { called = true }
        await settle(model)

        #expect(model.isCompleted)
        #expect(called)
        let user = try #require(try deps.store.currentUser())
        let plans = try deps.store.plans(for: user.id)
        #expect(plans.count == 1)
        #expect(plans.first?.userID == user.id)
    }

    @Test("A failed generation writes no plan, keeps the first profile, and says why")
    func failureKeepsProfileWritesNoPlan() async throws {
        let deps = try dependencies(RefusingGenerator())
        let model = OnboardingModel(dependencies: deps)
        answerEverything(model)

        model.saveUserProfile()
        await settle(model)

        #expect(model.generationFailure == .failed)
        #expect(!model.isCompleted)
        let user = try #require(try deps.store.currentUser())
        #expect(try deps.store.plans(for: user.id).isEmpty)
    }

    @Test("A failed regeneration leaves the stored plan exactly where it was")
    func failedRegenerationLeavesPlan() async throws {
        let store = TrainingStore(container: try TrainingStore.container(inMemory: true))
        let first = OnboardingModel(dependencies: AppDependencies(
            store: store, planGenerator: WeekPlanGenerator(), breadcrumbs: NoBreadcrumbs()))
        answerEverything(first)
        first.saveUserProfile()
        await settle(first)
        let user = try #require(try store.currentUser())
        let before = try store.plans(for: user.id)

        let again = OnboardingModel(dependencies: AppDependencies(
            store: store, planGenerator: RefusingGenerator(), breadcrumbs: NoBreadcrumbs()))
        again.saveUserProfile()
        await settle(again)

        #expect(again.generationFailure == .failed)
        #expect(try store.plans(for: user.id).map(\.id) == before.map(\.id))
    }

    // MARK: - Which forms come back filled in

    @Test("A step offers nothing back until it has been answered")
    func anUnansweredStepIsNotSeeded() throws {
        let model = OnboardingModel(dependencies: try dependencies())

        #expect(model.filled(for: .basicInfo, editing: false) == nil)

        model.updateBasicInfo(firstName: "Alex", age: 30, gender: .male, experience: .beginner)

        #expect(model.filled(for: .basicInfo, editing: false)?.firstName == "Alex")
        #expect(model.filled(for: .bodyMetrics, editing: false) == nil)
    }

    @Test("Editing seeds a step that was never answered in this run")
    func editingAlwaysSeeds() throws {
        let model = OnboardingModel(dependencies: try dependencies())

        #expect(model.filled(for: .setup, editing: true) != nil)
    }

    @Test("Answered steps accumulate rather than replace one another")
    func answeredStepsAddUp() throws {
        let model = OnboardingModel(dependencies: try dependencies())

        model.updateBasicInfo(firstName: "Alex", age: 30, gender: .male, experience: .beginner)
        model.updateFitnessGoal(.muscleGain)

        #expect(model.answeredSteps == [.basicInfo, .goals])
    }

    // MARK: - Returning to a saved profile

    @Test("A returning client starts from the profile they saved")
    func aStoredProfileIsLoadedOnInit() async throws {
        let dependencies = try dependencies()
        let first = OnboardingModel(dependencies: dependencies)
        answerEverything(first)
        first.saveUserProfile()
        await settle(first)

        let returning = OnboardingModel(dependencies: dependencies)

        #expect(returning.profile.firstName == "Alex")
        #expect(returning.hasCompletedOnboarding())
    }

    @Test("A client with nothing saved has not completed onboarding")
    func afreshInstallHasNoProfile() throws {
        let model = OnboardingModel(dependencies: try dependencies())

        #expect(!model.hasCompletedOnboarding())
    }

    @Test("Updating the profile alone keeps the weeks already trained")
    func updatingTheProfileKeepsThePlan() async throws {
        let dependencies = try dependencies()
        let first = OnboardingModel(dependencies: dependencies)
        answerEverything(first)
        first.saveUserProfile()
        await settle(first)
        let store = dependencies.store
        let user = try #require(try store.currentUser())
        let before = try store.plans(for: user.id).map(\.weekNumber)

        let editing = OnboardingModel(dependencies: dependencies)
        editing.updateBasicInfo(firstName: "Sam", age: 31, gender: .male, experience: .advanced)
        var done = false
        editing.updateProfileOnly { done = true }
        for _ in 0..<100 where !done { try? await Task.sleep(for: .milliseconds(20)) }

        let after = try #require(try store.currentUser())
        #expect(after.firstName == "Sam")
        #expect(after.id == user.id)
        #expect(try store.plans(for: user.id).map(\.weekNumber) == before)
    }

    private struct SlowGenerator: PlanGenerator {
        func generate(_ request: PlanRequest) async -> PlanGenerationResult {
            try? await Task.sleep(for: .milliseconds(400))
            return await WeekPlanGenerator().generate(request)
        }
    }

    // The model outlives every screen that uses it, so a second run must not
    // start wearing the first one's result: the wait reads isCompleted to decide
    // it is over, and a stale true sends the client back before a plan exists.
    @Test("Asking for another plan stops claiming the last one is ready")
    func aSecondRunDoesNotInheritTheFirstResult() async throws {
        let dependencies = try dependencies(SlowGenerator())
        let model = OnboardingModel(dependencies: dependencies)
        answerEverything(model)
        model.saveUserProfile()
        await settle(model)
        #expect(model.isCompleted)

        model.saveUserProfile()

        #expect(!model.isCompleted)
    }

    // The model outlives the screen, so a run nobody is waiting for could still
    // write a week nobody was charged for. Giving up cancels it first.
    @Test("A generation given up on writes no plan and reports nothing complete")
    func anAbandonedGenerationWritesNoPlan() async throws {
        let dependencies = try dependencies(SlowGenerator())
        let model = OnboardingModel(dependencies: dependencies)
        answerEverything(model)

        model.saveUserProfile()
        model.cancelRun()
        try? await Task.sleep(for: .milliseconds(800))

        #expect(!model.isCompleted)
        #expect(try dependencies.store.hasUsers() == false)
    }

    // Charged in the turn the week is written, not by the screen that asked for
    // it: that screen waits over a second after the save, and the process can
    // end inside that wait with the week already on disk.
    @Test("The week that is written is the week that is charged for")
    func aWrittenWeekIsCharged() async throws {
        let charges = Charges()
        let dependencies = try dependencies()
        let model = OnboardingModel(dependencies: dependencies, charge: charges.record)
        answerEverything(model)

        model.saveUserProfile()
        await settle(model)

        let user = try #require(try dependencies.store.currentUser())
        #expect(try dependencies.store.plans(for: user.id).count == 1)
        #expect(charges.count == 1)
    }

    @Test("A generation that wrote no week costs nothing")
    func aRefusedGenerationCostsNothing() async throws {
        let charges = Charges()
        let model = OnboardingModel(
            dependencies: try dependencies(RefusingGenerator()), charge: charges.record
        )
        answerEverything(model)

        model.saveUserProfile()
        await settle(model)

        #expect(charges.count == 0)
    }

    // The profile replaces the stored one and carries every week with it, so
    // the first week of the new plan has to land in the same save: a client who
    // starts over is never left with a plan screen and no plan.
    @Test("A fresh plan replaces the client and their weeks in one go")
    func aFreshPlanIsWrittenWithTheProfile() async throws {
        let dependencies = try dependencies()
        let first = OnboardingModel(dependencies: dependencies)
        answerEverything(first)
        first.saveUserProfile()
        await settle(first)
        let before = try #require(try dependencies.store.currentUser())

        let again = OnboardingModel(dependencies: dependencies)
        answerEverything(again, liftingUnits: .imperial)
        again.saveUserProfile()
        await settle(again)

        let user = try #require(try dependencies.store.currentUser())
        #expect(user.id == before.id)
        #expect(try dependencies.store.plans(for: user.id).map(\.weekNumber) == [1])
    }

    @Test("A preferred name is stored without the space that was typed after it")
    func aPreferredNameIsStoredTrimmed() throws {
        let model = OnboardingModel(dependencies: try dependencies())

        model.updateBasicInfo(
            firstName: "Jericho ", age: 30, gender: .male, experience: .beginner
        )

        #expect(model.profile.firstName == "Jericho")
    }

    @Test("Measurements that were typed but not submitted are given back")
    func measurementsTypedButNotSubmittedAreGivenBack() throws {
        let model = OnboardingModel(dependencies: try dependencies())

        model.bodyMetricsEntry = BodyMetricsEntry(height: "5", weight: "154", useMetric: false)

        #expect(model.bodyMetricsEntry
            == BodyMetricsEntry(height: "5", weight: "154", useMetric: false))
    }

    @Test("Submitting the measurements step clears what it was holding")
    func submittingTheMeasurementsStepClearsIt() throws {
        let model = OnboardingModel(dependencies: try dependencies())
        model.bodyMetricsEntry = BodyMetricsEntry(height: "175", weight: "70", useMetric: true)

        model.updateBodyMetrics(height: 175, weight: 70, units: .metric)

        #expect(model.bodyMetricsEntry == nil)
    }

    @Test("An answer that was typed but not submitted is given back for every step")
    func everyStepGivesBackWhatWasNotSubmitted() throws {
        let model = OnboardingModel(dependencies: try dependencies())

        model.basicInfoEntry = BasicInfoEntry(
            firstName: "Jericho", age: "30", gender: .male, experience: .beginner)
        model.fitnessGoalEntry = FitnessGoalEntry(goal: .muscleGain)
        model.workoutSetupEntry = WorkoutSetupEntry(
            equipment: [.dumbbell], liftingUnits: .metric, daysPerWeek: 3, duration: 45)
        model.limitationsEntry = LimitationsEntry(injuries: [], noneSelected: true)

        #expect(model.basicInfoEntry?.firstName == "Jericho")
        #expect(model.fitnessGoalEntry?.goal == .muscleGain)
        #expect(model.workoutSetupEntry?.daysPerWeek == 3)
        #expect(model.limitationsEntry?.noneSelected == true)
    }

    @Test("Submitting a step clears what that step was holding")
    func submittingAStepClearsWhatItHeld() throws {
        let model = OnboardingModel(dependencies: try dependencies())
        model.basicInfoEntry = BasicInfoEntry(
            firstName: "Jericho", age: "30", gender: .male, experience: .beginner)
        model.fitnessGoalEntry = FitnessGoalEntry(goal: .muscleGain)
        model.workoutSetupEntry = WorkoutSetupEntry(
            equipment: [.dumbbell], liftingUnits: .metric, daysPerWeek: 3, duration: 45)
        model.limitationsEntry = LimitationsEntry(injuries: [], noneSelected: true)

        model.updateBasicInfo(
            firstName: "Jericho", age: 30, gender: .male, experience: .beginner)
        model.updateFitnessGoal(.muscleGain)
        model.updateWorkoutSetup(
            equipment: [.dumbbell], liftingUnits: .metric, daysPerWeek: 3, duration: 45)
        model.updateLimitations(injuries: [])

        #expect(model.basicInfoEntry == nil)
        #expect(model.fitnessGoalEntry == nil)
        #expect(model.workoutSetupEntry == nil)
        #expect(model.limitationsEntry == nil)
    }

    // Skipping the written week keeps the one the app owes them: nothing was
    // generated, so nothing is charged and the generator is never asked.
    @Test("Starting with their own week saves an empty one and charges nothing")
    func startingWithTheirOwnWeek() throws {
        let dependencies = try dependencies(RefusingGenerator())
        let charges = Charges()
        let model = OnboardingModel(dependencies: dependencies, charge: charges.record)
        answerEverything(model)
        var arrived = false

        model.startWithOwnWeek { arrived = true }

        #expect(arrived)
        #expect(charges.count == 0)
        let user = try #require(try dependencies.store.currentUser())
        let week = try #require(try dependencies.store.plan(for: user.id, weekNumber: 1))
        #expect(week.origin == .custom)
        #expect(week.workoutDays.isEmpty)
        #expect(week.startDate == WorkoutWeek.startOfDay())
        #expect(model.hasCompletedOnboarding())
    }
}
