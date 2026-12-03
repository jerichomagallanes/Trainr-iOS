import Foundation
import Testing
@testable import Trainr

// The pause between sets. Nobody starts it: it follows a tick, runs for as
// long as that movement asks, and writes nothing.
@MainActor
@Suite("The rest between sets")
struct RestBetweenSetsTests {

    private let dependencies: AppDependencies
    private let userID: UUID

    init() throws {
        let store = TrainingStore(container: try TrainingStore.container(inMemory: true))
        dependencies = AppDependencies(
            store: store, planGenerator: WeekPlanGenerator(), breadcrumbs: NoBreadcrumbs()
        )
        let profile = UserProfile(firstName: "Alex", age: 30)
        try store.saveUser(profile)
        userID = profile.id
    }

    private func exercise(_ key: String, rest: Int?, superset: Int? = nil) -> WorkoutExercise {
        WorkoutExercise(
            exerciseKey: key, name: key, measure: .weightAndReps,
            sets: (1...2).map { ExerciseSet(setNumber: $0, targetReps: 10, targetWeightKg: 20) },
            durationMinutes: 5, restTime: rest, supersetGroup: superset
        )
    }

    private func loaded(_ exercises: [WorkoutExercise]) throws -> RoutineDetailModel {
        try dependencies.store.savePlan(WeeklyPlan(
            userID: userID, weekNumber: 1, title: "Week 1", startDate: WorkoutWeek.startOfDay(),
            workoutDays: [
                WorkoutDay(
                    dayNumber: 1, title: "Today", duration: 20,
                    exerciseCount: exercises.count, exercises: exercises
                )
            ]
        ))
        let model = RoutineDetailModel(dependencies: dependencies, dayNumber: 1)
        model.load()
        return model
    }

    private func tick(_ model: RoutineDetailModel, _ position: Int, set number: Int, done: Bool = true) {
        var set = model.state.routine.exercises[position - 1].sets[number - 1]
        set.isCompleted = done
        model.update(set, at: position)
    }

    private var rows: WorkoutExercise { exercise("bent_over_row", rest: 90) }
    private var squats: WorkoutExercise { exercise("goblet_squat", rest: 60) }

    @Test("Ticking a set starts the rest that movement asks for")
    func tickingStartsTheRest() throws {
        let model = try loaded([rows, squats])

        tick(model, 1, set: 1)

        let rest = try #require(model.state.rest)
        #expect(rest.remainingSeconds == 90)
        #expect(model.restTick(at: Date().addingTimeInterval(30)))
        #expect([59, 60].contains(model.state.rest?.remainingSeconds ?? 0))
        model.screenWentAway()
    }

    @Test("The rest ends itself and says so once")
    func theRestEndsItself() throws {
        let model = try loaded([rows, squats])
        var announced = 0
        model.onRestFinished = { announced += 1 }

        tick(model, 2, set: 1)
        let stillRunning = model.restTick(at: Date().addingTimeInterval(61))

        #expect(!stillRunning)
        #expect(model.state.rest == nil)
        #expect(announced == 1)
        // It ticked nothing and wrote nothing: the next set is still to do.
        #expect(!model.state.routine.exercises[1].sets[1].isCompleted)
        model.screenWentAway()
    }

    @Test("A movement whose rest is off starts none")
    func restOffStartsNone() throws {
        let model = try loaded([exercise("bent_over_row", rest: 0), squats])

        tick(model, 1, set: 1)

        #expect(model.state.rest == nil)
    }

    @Test("Un-ticking the set takes its rest back")
    func unTickingTakesItBack() throws {
        let model = try loaded([rows, squats])

        tick(model, 1, set: 1)
        tick(model, 1, set: 1, done: false)

        #expect(model.state.rest == nil)
    }

    @Test("The set that ends the session is followed by no rest")
    func noRestAfterTheLastSet() throws {
        let model = try loaded([rows])

        tick(model, 1, set: 1)
        tick(model, 1, set: 2)

        #expect(model.state.rest == nil)
    }

    @Test("More time is added a step at a time, and skipping ends it quietly")
    func moreTimeAndSkip() throws {
        let model = try loaded([rows, squats])
        var announced = 0
        model.onRestFinished = { announced += 1 }

        tick(model, 1, set: 1)
        model.extendRest()
        #expect(model.state.rest?.totalSeconds == 90 + RoutineDetailModel.restStepSeconds)
        #expect([104, 105].contains(model.state.rest?.remainingSeconds ?? 0))

        model.skipRest()

        #expect(model.state.rest == nil)
        #expect(!model.restTick(at: Date().addingTimeInterval(500)))
        #expect(announced == 0)
    }

    // Back to back means no rest between the two, and the screen goes to the
    // one still to do. The rest comes when the round is finished.
    @Test("In a superset the rest waits for the round")
    func aSupersetRestsAfterTheRound() throws {
        let model = try loaded([
            exercise("bent_over_row", rest: 90, superset: 1),
            exercise("goblet_squat", rest: 60, superset: 1)
        ])
        #expect(model.state.routine.exercises.map(\.supersetLetter) == [0, 0])

        tick(model, 1, set: 1)
        #expect(model.state.rest == nil)
        #expect(model.state.scrollToPosition == 2)

        tick(model, 2, set: 1)
        #expect(model.state.rest?.remainingSeconds == 60)
        model.screenWentAway()
    }

    // A group one movement belongs to on its own is not a superset.
    @Test("A movement left alone in its superset rests like any other")
    func aLoneMovementRests() throws {
        let model = try loaded([exercise("bent_over_row", rest: 90, superset: 1), squats])

        #expect(model.state.routine.exercises[0].supersetLetter == nil)
        tick(model, 1, set: 1)

        #expect(model.state.rest?.remainingSeconds == 90)
        model.screenWentAway()
    }

    // A set that is a span of time is ticked like any other: there is no
    // countdown of its own to start, and its rest follows the tick.
    @Test("Ticking a timed set starts its rest")
    func aTimedSetStartsItsRest() throws {
        let plank = WorkoutExercise(
            exerciseKey: "plank", name: "plank", measure: .duration,
            sets: (1...2).map { ExerciseSet(setNumber: $0, targetSeconds: 45) },
            durationMinutes: 2, restTime: 30
        )
        let model = try loaded([plank, rows])

        tick(model, 1, set: 1)

        #expect(model.state.rest?.remainingSeconds == 30)
        model.screenWentAway()
    }

    @Test("Taking time off a rest moves its end closer")
    func takingTimeOffShortensTheRest() throws {
        let model = try loaded([rows, squats])
        tick(model, 1, set: 1)

        model.shortenRest()

        let rest = try #require(model.state.rest)
        #expect(rest.remainingSeconds == 90 - RoutineDetailModel.restStepSeconds)
        #expect(rest.totalSeconds == 90 - RoutineDetailModel.restStepSeconds)
        model.screenWentAway()
    }

    // Less than a step left is the same as skipping: over at once, and not
    // announced, because nobody waited for it to run out.
    @Test("Taking off more than is left ends the rest without saying so")
    func takingOffMoreThanIsLeftEndsItSilently() throws {
        let short = exercise("bent_over_row", rest: 10)
        let model = try loaded([short, squats])
        var announced = 0
        model.screenCameBack(restOver: { announced += 1 })
        tick(model, 1, set: 1)

        model.shortenRest()

        #expect(model.state.rest == nil)
        #expect(announced == 0)
        model.screenWentAway()
    }

    // The chip on the movement writes the same stored rest the editor does,
    // so the next tick runs for what was chosen.
    @Test("Choosing a rest on the workout is what the next tick runs for")
    func theChosenRestIsTheNextRest() throws {
        let model = try loaded([rows, squats])

        model.setRest(45, at: 1)
        tick(model, 1, set: 1)

        #expect(model.state.routine.exercises[0].restSeconds == 45)
        #expect(model.state.rest?.remainingSeconds == 45)
        let stored = try #require(try dependencies.store.plan(for: userID, weekNumber: 1))
        #expect(stored.workoutDays[0].exercises[0].restTime == 45)
        model.screenWentAway()
    }

    @Test("A rest turned off starts nothing")
    func aRestTurnedOffStartsNothing() throws {
        let model = try loaded([rows, squats])

        model.setRest(0, at: 1)
        tick(model, 1, set: 1)

        #expect(model.state.rest == nil)
        model.screenWentAway()
    }

    // A rest already counting was chosen before the change: it keeps its
    // length, and the next one takes the new one.
    @Test("A rest already counting keeps its length when the chip changes")
    func aRunningRestKeepsItsLength() throws {
        let model = try loaded([rows, squats])
        tick(model, 1, set: 1)

        model.setRest(30, at: 1)

        #expect(model.state.rest?.totalSeconds == 90)
        model.screenWentAway()
    }

    // A rest that ran out while the screen was away is simply over: nobody is
    // told about an end they could not have acted on.
    @Test("A rest that ran out while the screen was away is over when it comes back")
    func comingBackCatchesUp() throws {
        let model = try loaded([rows, squats])
        var announced = 0

        tick(model, 1, set: 1)
        model.screenWentAway()
        #expect(model.state.rest != nil)
        model.screenCameBack(restOver: { announced += 1 })

        #expect(model.state.rest != nil)
        #expect(announced == 0)
        model.screenWentAway()
    }
}
