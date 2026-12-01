import Foundation
import Testing
@testable import Trainr

// Stands in for the lock screen: it remembers what it was told and says nothing.
nonisolated final class RecordingTimerAlerts: TimerAlerts, @unchecked Sendable {

    private let lock = NSLock()
    private var ends: [Countdown: Date] = [:]
    private var cancellations: [Countdown: Int] = [:]
    private var sightings = 0

    // Nil when nothing is scheduled for that countdown.
    func scheduledEnd(_ countdown: Countdown = .rest) -> Date? { lock.withLock { ends[countdown] } }

    func timesCalledOff(_ countdown: Countdown = .rest) -> Int {
        lock.withLock { cancellations[countdown] ?? 0 }
    }

    var timesSeen: Int { lock.withLock { sightings } }

    func schedule(_ countdown: Countdown, endingAt end: Date) { lock.withLock { ends[countdown] = end } }

    func cancel(_ countdown: Countdown) {
        lock.withLock {
            ends[countdown] = nil
            cancellations[countdown, default: 0] += 1
        }
    }

    func seen() { lock.withLock { sightings += 1 } }
}

// The notification centre, answering as a test tells it to.
nonisolated final class FakeNotificationCenter: TimerNotificationCenter, @unchecked Sendable {

    private let lock = NSLock()
    private let allowed: Bool
    private var log: [String] = []
    private var intervals: [TimeInterval] = []

    init(allowed: Bool = true) { self.allowed = allowed }

    var events: [String] { lock.withLock { log } }
    var delivered: [TimeInterval] { lock.withLock { intervals } }

    func mayNotify() async -> Bool {
        lock.withLock { log.append("ask") }
        return allowed
    }

    func deliver(_ countdown: Countdown, after interval: TimeInterval) {
        lock.withLock {
            log.append("deliver \(countdown)")
            intervals.append(interval)
        }
    }

    func withdrawPending(_ countdown: Countdown) {
        lock.withLock { log.append("withdrawPending \(countdown)") }
    }

    func withdrawDelivered(_ countdowns: [Countdown]) {
        lock.withLock { log.append("withdrawDelivered \(countdowns.map { "\($0)" }.joined(separator: "+"))") }
    }
}

@MainActor
@Suite("Saying a countdown is over on the lock screen")
struct TimerAlertsTests {

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func rest(_ seconds: Int = 90) -> RestTimerUi {
        .started(exerciseID: nil, setNumber: 1, seconds: seconds, from: start)
    }

    // MARK: - The countdown and its alert

    // The app stops counting when it is suspended, so the end of the rest is
    // handed to the system as well, for the lock screen to say.
    @Test("A rest that starts is handed over for the moment it ends")
    func aStartedRestIsScheduled() {
        let alerts = RecordingTimerAlerts()
        let clock = RestClock(alerts: alerts)

        clock.start(rest(90))

        #expect(alerts.scheduledEnd() == start.addingTimeInterval(90))
        clock.cancel()
    }

    @Test("More time moves the alert with the rest")
    func moreTimeMovesTheAlert() {
        let alerts = RecordingTimerAlerts()
        let clock = RestClock(alerts: alerts)
        clock.start(rest(90))

        clock.extend(by: 15, at: start)

        #expect(alerts.scheduledEnd() == start.addingTimeInterval(105))
        clock.cancel()
    }

    @Test("A rest that is skipped or taken back calls its alert off")
    func aCancelledRestCallsItsAlertOff() {
        let alerts = RecordingTimerAlerts()
        let clock = RestClock(alerts: alerts)

        clock.start(rest())
        clock.cancel()
        #expect(alerts.scheduledEnd() == nil)

        clock.start(rest())
        clock.takeBack(exerciseID: nil, setNumber: 1)
        #expect(alerts.scheduledEnd() == nil)
        #expect(alerts.timesCalledOff() == 2)
    }

    @Test("With no rest running there is nothing to call off")
    func nothingToCallOff() {
        let alerts = RecordingTimerAlerts()
        let clock = RestClock(alerts: alerts)

        clock.cancel()
        clock.pause()

        #expect(alerts.timesCalledOff() == 0)
    }

    // Calling it off as the rest runs out would race the alert it is: the
    // screen's own count and the system's reach the end together.
    @Test("A rest that runs out leaves its alert to ring")
    func aRestThatRunsOutLeavesItsAlert() {
        let alerts = RecordingTimerAlerts()
        let clock = RestClock(alerts: alerts)
        var announced = 0
        clock.onFinished = { announced += 1 }
        clock.start(rest(60))

        let stillRunning = clock.tick(at: start.addingTimeInterval(60))

        #expect(!stillRunning)
        #expect(clock.rest == nil)
        #expect(announced == 1)
        #expect(alerts.timesCalledOff() == 0)
    }

    // A rest with no bar to come back to has nothing to announce, and one
    // still running when the screen returns is handed over again.
    @Test("The alert leaves with the screen and comes back with it")
    func theAlertFollowsTheScreen() {
        let alerts = RecordingTimerAlerts()
        let clock = RestClock(alerts: alerts)
        clock.start(rest(90))

        clock.pause()
        #expect(alerts.scheduledEnd() == nil)
        #expect(clock.rest != nil)

        clock.resume(at: start.addingTimeInterval(20))
        #expect(alerts.scheduledEnd() == start.addingTimeInterval(90))
        clock.cancel()
    }

    @Test("A rest that ran out while the screen was away schedules nothing on return")
    func aRestOverOnReturnSchedulesNothing() {
        let alerts = RecordingTimerAlerts()
        let clock = RestClock(alerts: alerts)
        clock.start(rest(30))
        clock.pause()

        clock.resume(at: start.addingTimeInterval(200))

        #expect(clock.rest == nil)
        #expect(alerts.scheduledEnd() == nil)
    }

    // MARK: - The workout screen

    @Test("Ticking a set on the workout screen hands its rest to the lock screen")
    func theScreenSchedulesTheRestItStarts() throws {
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
                    dayNumber: 1, title: "Today", duration: 20, exerciseCount: 1,
                    exercises: [
                        WorkoutExercise(
                            exerciseKey: "bent_over_row", name: "Rows", measure: .weightAndReps,
                            sets: (1...2).map {
                                ExerciseSet(setNumber: $0, targetReps: 10, targetWeightKg: 20)
                            },
                            durationMinutes: 5, restTime: 90
                        )
                    ]
                )
            ]
        ))
        let model = RoutineDetailModel(dependencies: dependencies, dayNumber: 1)
        model.load()

        var set = model.state.routine.exercises[0].sets[0]
        set.isCompleted = true
        model.update(set, at: 1)

        let rest = try #require(model.state.rest)
        #expect(alerts.scheduledEnd() == rest.endsAt)

        model.skipRest()
        #expect(alerts.scheduledEnd() == nil)
    }

    // MARK: - A hold's own countdown

    private func heldDay(
        seconds: Int = 45, alerts: RecordingTimerAlerts
    ) throws -> RoutineDetailModel {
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
                            sets: [ExerciseSet(setNumber: 1, targetSeconds: seconds)],
                            durationMinutes: 1
                        )
                    ]
                )
            ]
        ))
        let model = RoutineDetailModel(dependencies: dependencies, dayNumber: 1)
        model.load()
        return model
    }

    // A plank is held with the phone on the floor, and the screen goes dark
    // long before a long hold is over.
    @Test("Starting a hold hands its end to the lock screen")
    func aStartedHoldIsScheduled() throws {
        let alerts = RecordingTimerAlerts()
        let model = try heldDay(alerts: alerts)

        model.startTimer(for: model.state.routine.exercises[0])

        #expect(alerts.scheduledEnd(.hold) == model.state.timer?.endsAt)
        #expect(alerts.scheduledEnd(.rest) == nil)
        model.stopTimer()
    }

    // A hold that is paused is not one the lock screen should end.
    @Test("Pausing a hold calls its alert off and resuming sets it for the new end")
    func pausingAndResumingMoveTheAlert() throws {
        let alerts = RecordingTimerAlerts()
        let model = try heldDay(alerts: alerts)
        model.startTimer(for: model.state.routine.exercises[0])

        model.pauseTimer()
        #expect(alerts.scheduledEnd(.hold) == nil)

        model.resumeTimer()
        #expect(alerts.scheduledEnd(.hold) == model.state.timer?.endsAt)
        #expect(alerts.scheduledEnd(.hold) != nil)
        model.stopTimer()
    }

    @Test("Stopping, resetting or ticking the set calls a hold's alert off")
    func endingAHoldCallsItsAlertOff() throws {
        let alerts = RecordingTimerAlerts()
        let model = try heldDay(alerts: alerts)
        let plank = model.state.routine.exercises[0]

        model.startTimer(for: plank)
        model.stopTimer()
        #expect(alerts.scheduledEnd(.hold) == nil)

        model.startTimer(for: plank)
        model.resetTimer()
        #expect(alerts.scheduledEnd(.hold) == nil)
        model.stopTimer()

        model.startTimer(for: plank)
        var held = plank.sets[0]
        held.isCompleted = true
        model.update(held, at: plank.position)
        #expect(alerts.scheduledEnd(.hold) == nil)
        model.screenWentAway()
    }

    // A hold with no screen to come back to has nothing to announce, and one
    // still running when the screen returns is handed over again.
    @Test("A hold's alert leaves with the screen and comes back with it")
    func aHoldsAlertFollowsTheScreen() throws {
        let alerts = RecordingTimerAlerts()
        let model = try heldDay(alerts: alerts)
        model.startTimer(for: model.state.routine.exercises[0])

        model.screenWentAway()
        #expect(alerts.scheduledEnd(.hold) == nil)

        model.screenCameBack(announcing: {})
        #expect(alerts.scheduledEnd(.hold) == model.state.timer?.endsAt)
        #expect(alerts.scheduledEnd(.hold) != nil)
        model.stopTimer()
    }

    // Calling it off as the hold runs out would race the alert it is.
    @Test("A hold that runs out leaves its alert to ring, and says so on screen")
    func aHoldThatRunsOutLeavesItsAlert() async throws {
        let alerts = RecordingTimerAlerts()
        let model = try heldDay(seconds: 1, alerts: alerts)
        var announced = 0
        model.onTimerFinished = { announced += 1 }

        model.startTimer(for: model.state.routine.exercises[0])
        let calledOffBefore = alerts.timesCalledOff(.hold)
        for _ in 0..<60 where model.state.timer?.isFinished != true {
            try? await Task.sleep(for: .milliseconds(100))
        }

        #expect(model.state.timer?.isFinished == true)
        #expect(announced == 1)
        #expect(alerts.timesCalledOff(.hold) == calledOffBefore)
    }

    // MARK: - The app leaving the front

    // The phone locking, or another app opening, with the workout on screen.
    // The lock screen keeps what it was given, because saying the end from
    // there is the whole point; and coming back, what ran out in between is
    // shown as over without an alarm for something already said.
    @Test("A hold the app was away for keeps its alert, is logged, and is not played back")
    func aHoldTheAppWasAwayFor() async throws {
        let alerts = RecordingTimerAlerts()
        let model = try heldDay(seconds: 1, alerts: alerts)
        var announced = 0
        model.screenCameBack(announcing: { announced += 1 })
        model.startTimer(for: model.state.routine.exercises[0])

        model.appWentAway()
        #expect(alerts.scheduledEnd(.hold) != nil)
        try? await Task.sleep(for: .milliseconds(1300))
        model.appCameBack(announcing: { announced += 1 })

        #expect(model.state.timer?.isFinished == true)
        #expect(model.state.routine.exercises[0].sets[0].actualSeconds == 1)
        #expect(announced == 0)
        model.screenWentAway()
    }

    @Test("A hold still running when the app comes back carries on and says its own end")
    func aHoldStillRunningCarriesOn() async throws {
        let alerts = RecordingTimerAlerts()
        let model = try heldDay(seconds: 2, alerts: alerts)
        var announced = 0
        model.screenCameBack(announcing: { announced += 1 })
        model.startTimer(for: model.state.routine.exercises[0])

        model.appWentAway()
        model.appCameBack(announcing: { announced += 1 })
        #expect(model.state.timer?.isRunning == true)
        #expect(alerts.scheduledEnd(.hold) != nil)

        for _ in 0..<80 where model.state.timer?.isFinished != true {
            try? await Task.sleep(for: .milliseconds(100))
        }
        #expect(announced == 1)
        model.screenWentAway()
    }

    // The workout is under another screen: the app coming and going is none
    // of its business, and nothing starts counting behind that screen.
    @Test("The app coming back does not wake a workout that is not on screen")
    func theAppComingBackLeavesAHiddenWorkoutAlone() throws {
        let alerts = RecordingTimerAlerts()
        let model = try heldDay(seconds: 30, alerts: alerts)
        var announced = 0
        model.screenCameBack(announcing: { announced += 1 })
        model.startTimer(for: model.state.routine.exercises[0])
        model.screenWentAway()
        #expect(alerts.scheduledEnd(.hold) == nil)

        model.appWentAway()
        model.appCameBack(announcing: { announced += 1 })

        #expect(alerts.scheduledEnd(.hold) == nil)
        #expect(announced == 0)
    }

    // MARK: - What reaches the notification centre

    @Test("With leave to notify, the notification is set for the time left")
    func theNotificationIsSetForTheTimeLeft() async {
        let center = FakeNotificationCenter()
        let now = start
        let planner = TimerAlertPlanner(center: center, now: { now })

        await planner.grant(.schedule(.rest, start.addingTimeInterval(90)))

        #expect(center.delivered == [90])
    }

    @Test("Without leave to notify, nothing is set")
    func withoutLeaveNothingIsSet() async {
        let center = FakeNotificationCenter(allowed: false)
        let now = start
        let planner = TimerAlertPlanner(center: center, now: { now })

        await planner.grant(.schedule(.rest, start.addingTimeInterval(90)))

        #expect(center.delivered.isEmpty)
    }

    // The question was on screen while the rest ran down, so the app was in
    // front for the end of it.
    @Test("A rest that ended while leave was being asked for sets nothing")
    func aRestAlreadyOverSetsNothing() async {
        let center = FakeNotificationCenter()
        let now = start.addingTimeInterval(120)
        let planner = TimerAlertPlanner(center: center, now: { now })

        await planner.grant(.schedule(.rest, start.addingTimeInterval(90)))

        #expect(center.delivered.isEmpty)
        #expect(center.events.contains("withdrawPending rest"))
    }

    @Test("Calling a rest off takes down what is waiting and what was said")
    func callingOffTakesBothDown() async {
        let center = FakeNotificationCenter()
        let planner = TimerAlertPlanner(center: center)

        await planner.grant(.cancel(.rest))

        #expect(center.events == ["withdrawPending rest", "withdrawDelivered rest"])
    }

    // A rest still running is still to be announced: coming back to the app
    // clears what was said, not what is waiting.
    @Test("Coming back to the app takes down only what was already said")
    func comingBackClearsOnlyWhatWasSaid() async {
        let center = FakeNotificationCenter()
        let planner = TimerAlertPlanner(center: center)

        await planner.grant(.seen)

        #expect(center.events == ["withdrawDelivered rest+hold"])
    }

    // Leave is asked for the first time a rest runs, and a rest skipped while
    // the question is up must still end with nothing waiting.
    @Test("Wishes are granted in the order they were made")
    func wishesKeepTheirOrder() async {
        let center = FakeNotificationCenter()
        let alerts = SystemTimerAlerts(center: center)

        alerts.schedule(.rest, endingAt: Date().addingTimeInterval(90))
        alerts.cancel(.rest)
        alerts.seen()

        for _ in 0..<100 where center.events.count < 5 {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(center.events == [
            "ask", "deliver rest", "withdrawPending rest", "withdrawDelivered rest",
            "withdrawDelivered rest+hold"
        ])
    }
}
