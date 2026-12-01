import Foundation
import Testing
@testable import Trainr

// How long the session has taken. Nobody starts or stops it: it runs from the
// first thing done to the day being finished, and it is kept with the day so
// leaving the screen does not lose it.
@MainActor
@Suite("The session clock")
struct SessionClockTests {

    // The time the tests say it is, moved the way a session moves it.
    @MainActor
    final class Now {
        var date = WorkoutWeek.startOfDay().addingTimeInterval(9 * 3600)
    }

    private let now = Now()
    private var wallClock: WallClock {
        let now = now
        return WallClock { now.date }
    }

    private func loaded(_ fixture: RoutineDetailFixture) -> RoutineDetailModel {
        fixture.loaded(day: fixture.firstDayNumber, wallClock: wallClock)
    }

    private func tick(_ model: RoutineDetailModel, _ position: Int, set number: Int, done: Bool = true) {
        var set = model.state.routine.exercises[position - 1].sets[number - 1]
        set.isCompleted = done
        model.update(set, at: position)
    }

    private func hold(_ model: RoutineDetailModel) throws -> ExerciseUi {
        try #require(model.state.routine.exercises.first { $0.measure == .duration })
    }

    @Test("A day nobody has started has no clock")
    func anUnstartedDayHasNoClock() throws {
        let model = loaded(try RoutineDetailFixture())

        #expect(model.state.session == nil)
    }

    @Test("The clock starts with the first set ticked and is kept with the day")
    func theClockStartsWithTheFirstTick() throws {
        let fixture = try RoutineDetailFixture()
        let model = loaded(fixture)

        tick(model, 1, set: 1)

        #expect(model.state.session == SessionClockUi(startedAt: now.date))
        #expect(try fixture.storedDay(fixture.firstDayNumber).startedAt == now.date)
        model.screenWentAway()
    }

    @Test("What is done afterwards does not start it again")
    func laterWorkDoesNotRestartIt() throws {
        let fixture = try RoutineDetailFixture()
        let model = loaded(fixture)
        let started = now.date

        tick(model, 1, set: 1)
        now.date = started.addingTimeInterval(6 * 60)
        tick(model, 1, set: 2)
        model.toggleExercise(at: 2)

        #expect(model.state.session?.startedAt == started)
        #expect(try fixture.storedDay(fixture.firstDayNumber).startedAt == started)
        model.screenWentAway()
    }

    // A hold is training too: the session does not wait for its tick.
    @Test("Starting a hold starts the clock")
    func aHoldStartsTheClock() throws {
        let model = loaded(try RoutineDetailFixture())

        model.startTimer(for: try hold(model))

        #expect(model.state.session?.startedAt == now.date)
        model.stopTimer()
    }

    @Test("Stopping a hold with nothing done is not having started")
    func aStoppedHoldWithNothingDoneIsNoSession() throws {
        let fixture = try RoutineDetailFixture()
        let model = loaded(fixture)

        model.startTimer(for: try hold(model))
        model.stopTimer()

        #expect(model.state.session == nil)
        #expect(try fixture.storedDay(fixture.firstDayNumber).startedAt == nil)
    }

    @Test("Taking back the only thing done is not having started")
    func takingBackTheOnlyTickClearsIt() throws {
        let fixture = try RoutineDetailFixture()
        let model = loaded(fixture)

        tick(model, 1, set: 1)
        tick(model, 1, set: 1, done: false)

        #expect(model.state.session == nil)
        #expect(try fixture.storedDay(fixture.firstDayNumber).startedAt == nil)
    }

    @Test("Taking back one of two things done leaves the clock running")
    func takingBackOneOfTwoLeavesIt() throws {
        let model = loaded(try RoutineDetailFixture())

        tick(model, 1, set: 1)
        tick(model, 2, set: 1)
        tick(model, 2, set: 1, done: false)

        #expect(model.state.session?.isRunning == true)
        model.screenWentAway()
    }

    @Test("Finishing the day stops the clock at the time it took")
    func finishingStopsTheClock() throws {
        let fixture = try RoutineDetailFixture()
        let model = loaded(fixture)
        let started = now.date

        tick(model, 1, set: 1)
        now.date = started.addingTimeInterval(41 * 60)
        model.completeRoutine()

        let session = try #require(model.state.session)
        #expect(!session.isRunning)
        #expect(session.startedAt == started)
        #expect(session.seconds(at: now.date.addingTimeInterval(3600)) == 41 * 60)
    }

    @Test("Starting over takes the clock with the ticks")
    func startingOverClearsIt() throws {
        let fixture = try RoutineDetailFixture()
        let model = loaded(fixture)

        tick(model, 1, set: 1)
        model.clearProgress()

        #expect(model.state.session == nil)
        #expect(try fixture.storedDay(fixture.firstDayNumber).startedAt == nil)
    }

    // Leaving the screen, or the app, loses nothing: the start is the day's.
    @Test("A session already under way comes back still counting")
    func aSessionUnderWayComesBack() throws {
        let fixture = try RoutineDetailFixture()
        let first = loaded(fixture)
        let started = now.date
        tick(first, 1, set: 1)
        first.screenWentAway()

        now.date = started.addingTimeInterval(12 * 60)
        let again = loaded(fixture)

        #expect(again.state.session == SessionClockUi(startedAt: started))
        #expect(again.state.session?.seconds(at: now.date) == 12 * 60)
    }

    // That session is over. What is done now begins another.
    @Test("A start left standing from long ago is replaced by the next thing done")
    func aStaleStartIsReplaced() throws {
        let fixture = try RoutineDetailFixture()
        let day = try fixture.storedDay(fixture.firstDayNumber)
        try fixture.dependencies.store.setSessionStart(
            now.date.addingTimeInterval(-9 * 3600), dayID: day.id
        )
        let model = loaded(fixture)
        #expect(model.state.session?.seconds(at: now.date) == nil)

        tick(model, 1, set: 1)

        #expect(model.state.session?.startedAt == now.date)
        model.screenWentAway()
    }

    // A finished day keeps the time it took; an unfinished one from a week
    // that is over was never timed to an end, so it shows none.
    @Test("A record shows the time a day took, and nothing for one never finished")
    func aRecordShowsTheTimeItTook() throws {
        let fixture = try RoutineDetailFixture(weekStartingDaysAgo: 8)
        let started = WorkoutWeek.startOfDay().addingTimeInterval(-8 * 86_400 + 9 * 3600)
        var finished = try fixture.storedDay(fixture.firstDayNumber)
        finished.startedAt = started
        finished.completedAt = started.addingTimeInterval(38 * 60)
        finished.status = .completed
        try fixture.dependencies.store.updateDay(finished)
        let abandoned = try fixture.storedDay(fixture.lastDayNumber)
        try fixture.dependencies.store.setSessionStart(started, dayID: abandoned.id)

        let record = fixture.loaded(day: fixture.firstDayNumber, wallClock: wallClock)
        let left = fixture.loaded(day: fixture.lastDayNumber, wallClock: wallClock)

        #expect(record.state.isReadOnly)
        #expect(record.state.session?.seconds(at: now.date) == 38 * 60)
        #expect(left.state.session == nil)
    }

    // The week after starts clean: a copied workout carries no clock with it.
    @Test("A workout copied into another week has not been started")
    func aCopiedWorkoutHasNotBeenStarted() throws {
        var day = try RoutineDetailFixture().storedDay(1)
        day.startedAt = now.date

        #expect(day.unlogged().startedAt == nil)
    }

    @Test("The clock reads in minutes and seconds, and in hours once there is one")
    func theClockReads() {
        #expect(SessionClockUi.display(0) == "0:00")
        #expect(SessionClockUi.display(59) == "0:59")
        #expect(SessionClockUi.display(754) == "12:34")
        #expect(SessionClockUi.display(3_723) == "1:02:03")
    }

    @Test("A clock set back behind the start shows nothing rather than a negative time")
    func aClockSetBackShowsNothing() {
        let session = SessionClockUi(startedAt: Date(timeIntervalSince1970: 10))

        #expect(session.seconds(at: Date(timeIntervalSince1970: 4)) == nil)
    }

    @Test("A session left standing for hours shows nothing")
    func aStaleSessionShowsNothing() {
        let session = SessionClockUi(startedAt: Date(timeIntervalSince1970: 0))

        #expect(session.seconds(at: Date(timeIntervalSince1970: SessionClockUi.staleAfter + 1)) == nil)
    }
}
