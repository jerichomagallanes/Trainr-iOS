import Foundation
import Testing
@testable import Trainr

@Suite("An edited workout, as it is stored")
struct WorkoutEditingStoreTests {

    private let dependencies: AppDependencies
    private var store: TrainingStore { dependencies.store }
    private let user = UserProfile(
        firstName: "Jericho", age: 30, gender: .male, weight: 80, fitnessGoal: .muscleGain,
        experienceLevel: .intermediate, availableEquipment: [.dumbbell, .barbell],
        workoutDaysPerWeek: 3, workoutDuration: 40
    )

    init() throws {
        let store = TrainingStore(container: try TrainingStore.container(inMemory: true))
        dependencies = AppDependencies(
            store: store, planGenerator: WeekPlanGenerator(), breadcrumbs: NoBreadcrumbs()
        )
    }

    // The sample week dated from today, nothing trained.
    private func seedWeek() throws -> WeeklyPlan {
        try store.saveUser(user)
        var plan = SampleWorkoutData.weekOne
        plan.userID = user.id
        plan.startDate = WorkoutWeek.startOfDay()
        plan.workoutDays = plan.workoutDays.map { day in
            var fresh = day.unlogged()
            fresh.id = day.id
            return fresh
        }
        try store.savePlan(plan)
        return try stored()
    }

    private func stored(week: Int = 1) throws -> WeeklyPlan {
        try #require(try store.plan(for: user.id, weekNumber: week))
    }

    private func save(_ draft: WorkoutDraft, over day: WorkoutDay?, in plan: WeeklyPlan) throws {
        try store.saveEditedDay(
            draft.day(from: day, fallbackTitle: "Workout")
                .described(for: user, catalog: dependencies.catalog),
            planID: plan.id
        )
    }

    // The promise the editor rests on: logged work is never touched. A set that
    // was performed keeps its record, its numbers and its id, because today's
    // adjustment and next week's progression both point at it.
    @Test("An edit keeps every record it did not touch and every number that was logged")
    func loggedWorkSurvivesAnEdit() throws {
        let plan = try seedWeek()
        let before = try #require(plan.workoutDays.last)
        let kept = before.exercises[0]
        let removed = before.exercises[1]
        var logged = kept.sets[0]
        logged.actualReps = 9
        logged.isCompleted = true
        logged.actualOrigin = .typed
        try store.updateSet(logged)
        let day = try #require(try store.day(id: before.id))
        let added = try #require(ExercisePrefill(catalog: dependencies.catalog).exercise(
            for: "barbell_bench_press", user: user, history: [], now: .now
        ))

        let draft = WorkoutDraft(day).removing(removed.id).addingSet(to: kept.id)
            .adding([added]).renamed("Mine")
        try save(draft, over: day, in: plan)

        let after = try #require(try store.day(id: day.id))
        #expect(after.title == "Mine")
        #expect(!after.exercises.map(\.id).contains(removed.id))
        #expect(after.exercises.last?.exerciseKey == "barbell_bench_press")
        #expect(after.exercises.last?.sets.count == added.sets.count)
        #expect(after.exerciseCount == after.exercises.count)

        let same = try #require(after.exercises.first)
        #expect(same.id == kept.id)
        #expect(same.sets.count == kept.sets.count + 1)
        #expect(Array(same.sets.map(\.id).prefix(kept.sets.count)) == kept.sets.map(\.id))
        #expect(same.sets[0].actualReps == 9)
        #expect(same.sets[0].isCompleted)
    }

    @Test("An edit makes the week the client's and leaves its other days alone")
    func theWeekBecomesTheirs() throws {
        let plan = try seedWeek()
        #expect(plan.origin == .generated)
        let day = try #require(plan.workoutDays.last)

        try save(WorkoutDraft(day).renamed("Mine"), over: day, in: plan)

        let after = try stored()
        #expect(after.origin == .custom)
        #expect(after.workoutDays.filter { $0.id != day.id } == plan.workoutDays.filter { $0.id != day.id })
    }

    @Test("A workout added to a free day is stored with its sets")
    func aNewWorkoutIsStored() throws {
        let plan = try seedWeek()
        let bench = try #require(ExercisePrefill(catalog: dependencies.catalog).exercise(
            for: "barbell_bench_press", user: user, history: [], now: .now
        ))
        let taken = Set(plan.workoutDays.map(\.dayNumber))
        let free = try #require((1...7).first { !taken.contains($0) })

        try save(WorkoutDraft(dayNumber: free).adding([bench]), over: nil, in: plan)

        let added = try #require(try stored().workoutDays.first { $0.dayNumber == free })
        #expect(added.title == "Workout")
        #expect(added.exercises.first?.sets.count == bench.sets.count)
        #expect(added.equipment == ["Barbell"])
        #expect(try stored().workoutDays.count == plan.workoutDays.count + 1)
    }

    @Test("Deleting a workout takes its records with it")
    func deletingRemovesTheDay() throws {
        let plan = try seedWeek()
        let day = try #require(plan.workoutDays.last)

        try store.deleteDays(ids: [day.id], planID: plan.id)

        #expect(try store.day(id: day.id) == nil)
        #expect(try store.exercise(id: day.exercises[0].id) == nil)
        #expect(try !stored().workoutDays.map(\.id).contains(day.id))
        #expect(try stored().origin == .custom)
    }

    // The week after an edited one is built from it as it stands, not from
    // what the app would have written for these answers.
    @Test("The week after an edited one keeps its shape and stays the client's")
    func nextWeekKeepsTheShape() async throws {
        let plan = try seedWeek()
        let day = try #require(plan.workoutDays.last)
        try save(WorkoutDraft(day).renamed("Mine"), over: day, in: plan)
        let edited = try stored()

        let result = await WeekPlanGenerator(catalog: dependencies.catalog).generate(PlanRequest(
            user: user, weekNumber: 2,
            startDate: try #require(edited.startDate).addingTimeInterval(7 * 86_400),
            history: [edited]
        ))
        guard case .generated(let next) = result else {
            Issue.record("no week")
            return
        }
        try store.savePlan(next)

        let read = try stored(week: 2)
        #expect(read.origin == .custom)
        #expect(read.workoutDays.map(\.title) == edited.workoutDays.map(\.title))
        #expect(read.workoutDays.map { $0.exercises.map(\.exerciseKey) }
            == edited.workoutDays.map { $0.exercises.map(\.exerciseKey) })
        #expect(read.workoutDays.map { $0.exercises.map(\.sets.count) }
            == edited.workoutDays.map { $0.exercises.map(\.sets.count) })
    }

    @Test("What was performed is listed newest first, and nothing else is")
    func performedSetsAreListed() throws {
        let plan = try seedWeek()
        let day = try #require(plan.workoutDays.last)
        let exercise = day.exercises[0]
        var ticked = exercise.sets[0]
        ticked.isCompleted = true
        ticked.actualOrigin = .confirmedTarget
        try store.updateSet(ticked)

        let sessions = try store.exerciseSessions(userID: user.id, exerciseKey: exercise.exerciseKey)

        #expect(sessions.first?.dayID == day.id)
        #expect(sessions.first?.sets.count == 1)
        // Ticked with nothing typed: the prescription is what was logged.
        #expect((sessions.first?.sets[0].reps ?? sessions.first?.sets[0].seconds)
            == (exercise.sets[0].targetReps ?? exercise.sets[0].targetSeconds))
        #expect(try store.recentExerciseKeys(userID: user.id, limit: 3).first == exercise.exerciseKey)
        #expect(try store.exerciseSessions(userID: user.id, exerciseKey: "never_trained").isEmpty)
    }

    // The plan screen's own operations, through the model that runs them.
    @Test("The plan offers the free days, copies onto one, and clears what was not trained")
    func thePlanCanBeShaped() throws {
        let plan = try seedWeek()
        let model = WeeklyPlanModel(dependencies: dependencies)
        model.refresh()
        let taken = Set(plan.workoutDays.map(\.dayNumber))
        #expect(model.state.freeDays.map(\.dayNumber) == (1...7).filter { !taken.contains($0) })

        let source = plan.workoutDays[0]
        let free = try #require(model.state.freeDays.first?.dayNumber)
        model.duplicateDay(source.id, to: free)
        let copy = try #require(model.state.plan.workoutDays.first { $0.dayNumber == free })
        #expect(copy.id != source.id)
        #expect(copy.title == source.title)
        #expect(copy.exercises.map(\.exerciseKey) == source.exercises.map(\.exerciseKey))

        // A day already taken is not somewhere a copy can land.
        model.duplicateDay(source.id, to: source.dayNumber)
        #expect(model.state.plan.workoutDays.count == plan.workoutDays.count + 1)

        model.deleteDay(copy.id)
        #expect(model.state.plan.workoutDays.count == plan.workoutDays.count)

        model.buildMyOwnWeek()
        #expect(model.state.plan.workoutDays.isEmpty)
        #expect(model.state.plan.origin == .custom)
    }

    // Logged work is never touched.
    @Test("A workout with logged work is neither deleted nor cleared")
    func loggedWorkoutsStay() throws {
        let plan = try seedWeek()
        let day = plan.workoutDays[0]
        var ticked = day.exercises[0].sets[0]
        ticked.isCompleted = true
        try store.updateSet(ticked)
        let model = WeeklyPlanModel(dependencies: dependencies)
        model.refresh()

        model.deleteDay(day.id)
        model.buildMyOwnWeek()

        #expect(model.state.plan.workoutDays.map(\.id) == [day.id])
    }

    @Test("The editor opens a workout, changes it, and writes it once saved")
    func theEditorSaves() throws {
        let plan = try seedWeek()
        let day = try #require(plan.workoutDays.last)
        let editor = WorkoutEditorModel(
            dependencies: dependencies, target: EditTarget(dayID: day.id, dayNumber: day.dayNumber)
        )
        editor.load()
        #expect(editor.state.hasLoaded)
        #expect(!editor.state.isUnavailable)
        #expect(!editor.state.hasChanges)

        editor.add(["barbell_bench_press"])
        editor.rename("  Chest day ")
        #expect(editor.state.hasChanges)
        #expect(try #require(try store.day(id: day.id)).title == day.title)

        #expect(editor.save(fallbackTitle: "Workout"))

        let saved = try #require(try store.day(id: day.id))
        #expect(saved.title == "Chest day")
        #expect(saved.exercises.last?.exerciseKey == "barbell_bench_press")
        #expect(saved.exercises.last?.sets.first?.targetWeightKg != nil)
    }

    @Test("A finished workout, and a day already taken, cannot be opened for editing")
    func recordsCannotBeEdited() throws {
        var plan = try seedWeek()
        var finished = plan.workoutDays[0]
        finished.status = .completed
        try store.updateDay(finished)
        plan = try stored()

        let record = WorkoutEditorModel(
            dependencies: dependencies,
            target: EditTarget(dayID: finished.id, dayNumber: finished.dayNumber)
        )
        record.load()
        #expect(record.state.isUnavailable)

        let taken = WorkoutEditorModel(
            dependencies: dependencies,
            target: EditTarget(dayID: nil, dayNumber: plan.workoutDays[1].dayNumber)
        )
        taken.load()
        #expect(taken.state.isUnavailable)
    }

    // Today's adjustment hides sets. The editor must open on the whole
    // workout, with the adjustment put back.
    @Test("The editor opens on the whole workout when today was adjusted")
    func anAdjustedDayOpensWhole() throws {
        let plan = try seedWeek()
        let day = try #require(plan.workoutDays.last)
        let decision = UnstuckPolicy(catalog: dependencies.catalog).decide(
            AdjustmentSnapshot(day: day, user: user),
            constraint: .lessTime(minutes: 15, scope: .wholeSession),
            requestID: "request-time"
        )
        guard case .proposed(let proposal, _) = decision,
              case .applied(let applied, _) = dependencies.adjustments.apply(
                proposal, dayID: day.id, reason: .lessTime, now: .now
              )
        else {
            Issue.record("the day was not adjusted")
            return
        }
        let adjusted = try #require(try store.day(id: day.id))
        #expect(adjusted.exercises.flatMap(\.sets).contains { $0.omittedBy != nil })

        let editor = WorkoutEditorModel(
            dependencies: dependencies, target: EditTarget(dayID: day.id, dayNumber: day.dayNumber)
        )
        editor.load()

        #expect(!editor.state.isUnavailable)
        #expect(editor.state.draft.exercises.map(\.exercise.exerciseKey) == day.exercises.map(\.exerciseKey))
        #expect(editor.state.draft.exercises.flatMap(\.exercise.sets).allSatisfy { $0.omittedBy == nil })
        #expect(try store.activeAdjustment(dayID: day.id) == nil)
        #expect(try store.adjustment(id: applied.id)?.undoneAt != nil)
    }

    // Both are choices about the plan, so both have to still be there when the
    // workout is read back, and again in the week that follows it.
    @Test("A superset and a chosen rest are stored and carried into next week")
    func supersetAndRestAreStoredAndCarried() async throws {
        let plan = try seedWeek()
        let day = try #require(plan.workoutDays.last)
        let draft = WorkoutDraft(day)
        let first = draft.exercises[0].id
        let second = draft.exercises[1].id

        try save(draft.pairing(first, with: second).resting(first, seconds: 75), over: day, in: plan)

        let stored = try #require(try self.stored().workoutDays.first { $0.id == day.id })
        #expect(stored.exercises[0].supersetGroup != nil)
        #expect(stored.exercises[1].supersetGroup == stored.exercises[0].supersetGroup)
        #expect(stored.exercises.dropFirst(2).allSatisfy { $0.supersetGroup == nil })
        #expect(stored.exercises[0].restTime == 75)

        let edited = try self.stored()
        let result = await WeekPlanGenerator(catalog: dependencies.catalog).generate(PlanRequest(
            user: user, weekNumber: 2,
            startDate: try #require(edited.startDate).addingTimeInterval(7 * 86_400),
            history: [edited]
        ))
        guard case .generated(let next) = result else {
            Issue.record("no week was written")
            return
        }
        let carried = try #require(next.workoutDays.first { $0.dayNumber == day.dayNumber })
        #expect(carried.exercises[0].supersetGroup != nil)
        #expect(carried.exercises[1].supersetGroup == carried.exercises[0].supersetGroup)
        #expect(carried.exercises[0].restTime == 75)
    }

    // A movement of the client's own goes through the same editor and the same
    // records as any other, and deleting it from their list takes nothing out
    // of the workout that already holds it.
    @Test("A movement of their own is stored in a workout and outlives being deleted")
    func anOwnMovementOutlivesItsDeletion() throws {
        let plan = try seedWeek()
        let day = try #require(plan.workoutDays.last)
        let made = try #require(try dependencies.ownExercises.create(OwnExerciseForm(
            name: "Landmine twist", equipment: .barbell, primary: .abdominals, measure: .weightAndReps
        )))
        let added = try #require(ExercisePrefill(catalog: dependencies.catalog).exercise(
            for: made.key, user: user, history: [], now: Date()
        ))

        try save(WorkoutDraft(day).adding([added]), over: day, in: plan)
        try dependencies.ownExercises.delete(key: made.key)

        let stored = try #require(try self.stored().workoutDays.first { $0.id == day.id }?.exercises.last)
        #expect(stored.exerciseKey == made.key)
        #expect(stored.name == "Landmine twist")
        #expect(stored.sets.count == 3)
        #expect(dependencies.catalog.own.isEmpty)
        #expect(dependencies.catalog[made.key]?.name == "Landmine twist")
    }
}
