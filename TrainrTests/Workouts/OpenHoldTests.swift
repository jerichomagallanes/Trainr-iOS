import Foundation
import Testing
@testable import Trainr

// A hold that says no length has nothing to count down from, so it is counted
// up until the person stops it, and what the watch read is what was held.
@MainActor
@Suite("A hold with no length to count down from")
struct OpenHoldTests {

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    // The workout under test, with what stands behind it.
    private struct Workout {
        let model: RoutineDetailModel
        let alerts: RecordingTimerAlerts
        let store: TrainingStore
    }

    private func openHolds() throws -> Workout {
        let alerts = RecordingTimerAlerts()
        let store = TrainingStore(container: try TrainingStore.container(inMemory: true))
        let dependencies = AppDependencies(
            store: store, planGenerator: WeekPlanGenerator(), breadcrumbs: NoBreadcrumbs(),
            timerAlerts: alerts
        )
        let profile = UserProfile(firstName: "Alex", age: 30)
        try store.saveUser(profile)
        try store.savePlan(WeeklyPlan(
            userID: profile.id, weekNumber: 1, title: "Week 1", startDate: WorkoutWeek.startOfDay(),
            workoutDays: [
                WorkoutDay(
                    dayNumber: 1, title: "Core", duration: 5, exerciseCount: 1,
                    exercises: [
                        WorkoutExercise(
                            exerciseKey: "plank", name: "Plank", measure: .duration,
                            sets: [ExerciseSet(setNumber: 1), ExerciseSet(setNumber: 2)],
                            durationMinutes: 2
                        )
                    ]
                )
            ]
        ))
        let model = RoutineDetailModel(dependencies: dependencies, dayNumber: 1)
        model.load()
        return Workout(model: model, alerts: alerts, store: store)
    }

    private var plank: (RoutineDetailModel) -> ExerciseUi { { $0.state.routine.exercises[0] } }

    // MARK: - The watch itself

    @Test("It counts up from nothing, in whole seconds held")
    func itCountsUp() {
        var timer = ExerciseTimerUi.countingUp(position: 1, setNumber: 1, from: start)

        #expect(timer.countsUp)
        #expect(timer.isRunning)
        #expect(timer.display == "0:00")

        let stillCounting = timer.advance(to: start.addingTimeInterval(23.9))
        #expect(stillCounting)
        #expect(timer.display == "0:23")
    }

    @Test("Pausing holds its time, resuming carries on, and resetting goes back to nothing")
    func pausingResumingAndResetting() {
        var timer = ExerciseTimerUi.countingUp(position: 1, setNumber: 1, from: start)

        timer.pause(at: start.addingTimeInterval(10))
        #expect(!timer.isRunning)
        #expect(timer.elapsed(at: start.addingTimeInterval(40)) == 10)

        timer.resume(at: start.addingTimeInterval(40))
        #expect(timer.elapsed(at: start.addingTimeInterval(45)) == 15)

        timer.reset()
        #expect(timer.display == "0:00")
        #expect(!timer.isRunning)
        #expect(timer.elapsed(at: start.addingTimeInterval(500)) == 0)
    }

    // Left running that long, nobody is holding anything any more.
    @Test("Left running for an hour, there is nothing left to count")
    func anHourIsAsLongAsItCounts() {
        var timer = ExerciseTimerUi.countingUp(position: 1, setNumber: 1, from: start)

        let stillCounting = timer.advance(to: start.addingTimeInterval(5 * 3600))
        #expect(!stillCounting)
        #expect(timer.elapsedSeconds == ExerciseTimerUi.longestOpenHold)
    }

    // MARK: - On the workout

    @Test("A hold that says no length is still the next one to time, and is counted up")
    func anOpenHoldIsCountedUp() throws {
        let workout = try openHolds()
        let (model, alerts) = (workout.model, workout.alerts)

        model.startTimer(for: plank(model))

        let timer = try #require(model.state.timer)
        #expect(timer.countsUp)
        #expect(timer.isRunning)
        #expect(timer.setNumber == 1)
        // Nothing ends it but the person, so there is no end to hand the lock screen.
        #expect(alerts.scheduledEnd(.hold) == nil)
        model.stopTimer()
    }

    @Test("Stopping it logs what it was held for on its set, ticks nothing, and the next times the next set")
    func stoppingLogsWhatWasHeld() async throws {
        let workout = try openHolds()
        let (model, store) = (workout.model, workout.store)
        model.startTimer(for: plank(model))
        try? await Task.sleep(for: .milliseconds(1200))

        model.stopTimer()

        let sets = plank(model).sets
        let held = try #require(sets[0].actualSeconds)
        #expect(held >= 1)
        #expect(sets[0].actualOrigin == .measured)
        #expect(!sets[0].isCompleted)
        #expect(sets[1].actualSeconds == nil)
        #expect(model.state.timer == nil)
        let user = try #require(try store.currentUser())
        let stored = try #require(try store.plan(for: user.id, weekNumber: 1))
        #expect(stored.workoutDays[0].exercises[0].sets[0].actualSeconds == held)

        model.startTimer(for: plank(model))
        #expect(model.state.timer?.setNumber == 2)
        model.stopTimer()
    }

    @Test("Stopped before a second has been held, there is nothing to log")
    func stoppedAtNothingLogsNothing() throws {
        let model = try openHolds().model

        model.startTimer(for: plank(model))
        model.stopTimer()

        #expect(plank(model).sets[0].actualSeconds == nil)
        #expect(model.state.timer == nil)
    }

    // Ticking the set is stopping the watch: what it read is what was held.
    @Test("Ticking the set while its hold is being counted logs what the watch read")
    func tickingLogsWhatTheWatchRead() async throws {
        let model = try openHolds().model
        model.startTimer(for: plank(model))
        try? await Task.sleep(for: .milliseconds(1200))

        var ticked = plank(model).sets[0]
        ticked.isCompleted = true
        model.update(ticked, at: 1)

        let set = plank(model).sets[0]
        #expect(set.isCompleted)
        #expect((set.actualSeconds ?? 0) >= 1)
        #expect(set.actualOrigin == .measured)
        #expect(model.state.timer == nil)
        model.screenWentAway()
    }

    // A time typed by hand is the person's word, and the watch does not argue.
    @Test("A time typed for the set is kept over what the watch read")
    func aTypedTimeIsKept() async throws {
        let model = try openHolds().model
        model.startTimer(for: plank(model))
        try? await Task.sleep(for: .milliseconds(1200))

        var typed = plank(model).sets[0]
        typed.actualSeconds = 40
        typed.isCompleted = true
        model.update(typed, at: 1)

        #expect(plank(model).sets[0].actualSeconds == 40)
        model.screenWentAway()
    }
}
