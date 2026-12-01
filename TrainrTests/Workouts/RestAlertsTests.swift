import Foundation
import Testing
@testable import Trainr

// Stands in for the lock screen: it remembers what it was told and says nothing.
nonisolated final class RecordingRestAlerts: RestAlerts, @unchecked Sendable {

    private let lock = NSLock()
    private var end: Date?
    private var cancellations = 0
    private var sightings = 0

    // Nil when nothing is scheduled.
    var scheduledEnd: Date? { lock.withLock { end } }
    var timesCalledOff: Int { lock.withLock { cancellations } }
    var timesSeen: Int { lock.withLock { sightings } }

    func schedule(endingAt end: Date) { lock.withLock { self.end = end } }

    func cancel() {
        lock.withLock {
            end = nil
            cancellations += 1
        }
    }

    func seen() { lock.withLock { sightings += 1 } }
}

// The notification centre, answering as a test tells it to.
nonisolated final class FakeNotificationCenter: RestNotificationCenter, @unchecked Sendable {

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

    func deliver(after interval: TimeInterval) {
        lock.withLock {
            log.append("deliver")
            intervals.append(interval)
        }
    }

    func withdrawPending() { lock.withLock { log.append("withdrawPending") } }

    func withdrawDelivered() { lock.withLock { log.append("withdrawDelivered") } }
}

@MainActor
@Suite("Saying a rest is over on the lock screen")
struct RestAlertsTests {

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func rest(_ seconds: Int = 90) -> RestTimerUi {
        .started(exerciseID: nil, setNumber: 1, seconds: seconds, from: start)
    }

    // MARK: - The countdown and its alert

    // The app stops counting when it is suspended, so the end of the rest is
    // handed to the system as well, for the lock screen to say.
    @Test("A rest that starts is handed over for the moment it ends")
    func aStartedRestIsScheduled() {
        let alerts = RecordingRestAlerts()
        let clock = RestClock(alerts: alerts)

        clock.start(rest(90))

        #expect(alerts.scheduledEnd == start.addingTimeInterval(90))
        clock.cancel()
    }

    @Test("More time moves the alert with the rest")
    func moreTimeMovesTheAlert() {
        let alerts = RecordingRestAlerts()
        let clock = RestClock(alerts: alerts)
        clock.start(rest(90))

        clock.extend(by: 15, at: start)

        #expect(alerts.scheduledEnd == start.addingTimeInterval(105))
        clock.cancel()
    }

    @Test("A rest that is skipped or taken back calls its alert off")
    func aCancelledRestCallsItsAlertOff() {
        let alerts = RecordingRestAlerts()
        let clock = RestClock(alerts: alerts)

        clock.start(rest())
        clock.cancel()
        #expect(alerts.scheduledEnd == nil)

        clock.start(rest())
        clock.takeBack(exerciseID: nil, setNumber: 1)
        #expect(alerts.scheduledEnd == nil)
        #expect(alerts.timesCalledOff == 2)
    }

    @Test("With no rest running there is nothing to call off")
    func nothingToCallOff() {
        let alerts = RecordingRestAlerts()
        let clock = RestClock(alerts: alerts)

        clock.cancel()
        clock.pause()

        #expect(alerts.timesCalledOff == 0)
    }

    // Calling it off as the rest runs out would race the alert it is: the
    // screen's own count and the system's reach the end together.
    @Test("A rest that runs out leaves its alert to ring")
    func aRestThatRunsOutLeavesItsAlert() {
        let alerts = RecordingRestAlerts()
        let clock = RestClock(alerts: alerts)
        var announced = 0
        clock.onFinished = { announced += 1 }
        clock.start(rest(60))

        let stillRunning = clock.tick(at: start.addingTimeInterval(60))

        #expect(!stillRunning)
        #expect(clock.rest == nil)
        #expect(announced == 1)
        #expect(alerts.timesCalledOff == 0)
    }

    // The lock screen said it when it happened. Coming back to the phone, the
    // bar has gone and nothing rings for a rest that ended minutes ago.
    @Test("An end the app was suspended through is not played back")
    func aLateEndIsNotPlayedBack() {
        let clock = RestClock(alerts: RecordingRestAlerts())
        var announced = 0
        clock.onFinished = { announced += 1 }
        clock.start(rest(60))

        let stillRunning = clock.tick(at: start.addingTimeInterval(60 + 300))

        #expect(!stillRunning)
        #expect(clock.rest == nil)
        #expect(announced == 0)
    }

    // A rest with no bar to come back to has nothing to announce, and one
    // still running when the screen returns is handed over again.
    @Test("The alert leaves with the screen and comes back with it")
    func theAlertFollowsTheScreen() {
        let alerts = RecordingRestAlerts()
        let clock = RestClock(alerts: alerts)
        clock.start(rest(90))

        clock.pause()
        #expect(alerts.scheduledEnd == nil)
        #expect(clock.rest != nil)

        clock.resume(at: start.addingTimeInterval(20))
        #expect(alerts.scheduledEnd == start.addingTimeInterval(90))
        clock.cancel()
    }

    @Test("A rest that ran out while the screen was away schedules nothing on return")
    func aRestOverOnReturnSchedulesNothing() {
        let alerts = RecordingRestAlerts()
        let clock = RestClock(alerts: alerts)
        clock.start(rest(30))
        clock.pause()

        clock.resume(at: start.addingTimeInterval(200))

        #expect(clock.rest == nil)
        #expect(alerts.scheduledEnd == nil)
    }

    // MARK: - The workout screen

    @Test("Ticking a set on the workout screen hands its rest to the lock screen")
    func theScreenSchedulesTheRestItStarts() throws {
        let alerts = RecordingRestAlerts()
        let store = TrainingStore(container: try TrainingStore.container(inMemory: true))
        let dependencies = AppDependencies(
            store: store, planGenerator: WeekPlanGenerator(), breadcrumbs: NoBreadcrumbs(),
            restAlerts: alerts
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
        #expect(alerts.scheduledEnd == rest.endsAt)

        model.skipRest()
        #expect(alerts.scheduledEnd == nil)
    }

    // MARK: - What reaches the notification centre

    @Test("With leave to notify, the notification is set for the time left")
    func theNotificationIsSetForTheTimeLeft() async {
        let center = FakeNotificationCenter()
        let now = start
        let planner = RestAlertPlanner(center: center, now: { now })

        await planner.grant(.schedule(start.addingTimeInterval(90)))

        #expect(center.delivered == [90])
    }

    @Test("Without leave to notify, nothing is set")
    func withoutLeaveNothingIsSet() async {
        let center = FakeNotificationCenter(allowed: false)
        let now = start
        let planner = RestAlertPlanner(center: center, now: { now })

        await planner.grant(.schedule(start.addingTimeInterval(90)))

        #expect(center.delivered.isEmpty)
    }

    // The question was on screen while the rest ran down, so the app was in
    // front for the end of it.
    @Test("A rest that ended while leave was being asked for sets nothing")
    func aRestAlreadyOverSetsNothing() async {
        let center = FakeNotificationCenter()
        let now = start.addingTimeInterval(120)
        let planner = RestAlertPlanner(center: center, now: { now })

        await planner.grant(.schedule(start.addingTimeInterval(90)))

        #expect(center.delivered.isEmpty)
        #expect(center.events.contains("withdrawPending"))
    }

    @Test("Calling a rest off takes down what is waiting and what was said")
    func callingOffTakesBothDown() async {
        let center = FakeNotificationCenter()
        let planner = RestAlertPlanner(center: center)

        await planner.grant(.cancel)

        #expect(center.events == ["withdrawPending", "withdrawDelivered"])
    }

    // A rest still running is still to be announced: coming back to the app
    // clears what was said, not what is waiting.
    @Test("Coming back to the app takes down only what was already said")
    func comingBackClearsOnlyWhatWasSaid() async {
        let center = FakeNotificationCenter()
        let planner = RestAlertPlanner(center: center)

        await planner.grant(.seen)

        #expect(center.events == ["withdrawDelivered"])
    }

    // Leave is asked for the first time a rest runs, and a rest skipped while
    // the question is up must still end with nothing waiting.
    @Test("Wishes are granted in the order they were made")
    func wishesKeepTheirOrder() async {
        let center = FakeNotificationCenter()
        let alerts = SystemRestAlerts(center: center)

        alerts.schedule(endingAt: Date().addingTimeInterval(90))
        alerts.cancel()
        alerts.seen()

        for _ in 0..<100 where center.events.count < 5 {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(center.events == [
            "ask", "deliver", "withdrawPending", "withdrawDelivered", "withdrawDelivered"
        ])
    }
}
