import Foundation
import Testing
@testable import Trainr

@MainActor
@Suite("Routine detail")
struct RoutineDetailModelTests {

    private let fixture: RoutineDetailFixture
    private var dependencies: AppDependencies { fixture.dependencies }
    private var userID: UUID { fixture.userID }
    private var firstDayNumber: Int { fixture.firstDayNumber }
    private var lastDayNumber: Int { fixture.lastDayNumber }

    private func loaded(day dayNumber: Int) -> RoutineDetailModel { fixture.loaded(day: dayNumber) }

    private func storedDay(_ dayNumber: Int) throws -> WorkoutDay { try fixture.storedDay(dayNumber) }

    // A countdown times a hold, so the tests about it start one on the plank.
    private func hold(_ model: RoutineDetailModel) throws -> ExerciseUi {
        try #require(model.state.routine.exercises.first { $0.measure == .duration })
    }

    init() throws {
        fixture = try RoutineDetailFixture()
    }

    // MARK: - Loading

    @Test("Nothing is drawn until the stored day has been read")
    func loadingIsAnnouncedOnlyOnce() throws {
        let model = RoutineDetailModel(dependencies: dependencies, dayNumber: firstDayNumber)
        #expect(!model.state.isLoaded)

        model.load()

        #expect(model.state.isLoaded)
        #expect(!model.state.routine.exercises.isEmpty)
    }

    @Test("The day number counts sessions rather than weekdays")
    func theDayNumberIsThePositionInTheWeek() throws {
        let plan = try #require(try dependencies.store.plan(for: userID, weekNumber: 1))
        let second = plan.workoutDays[1]

        let model = loaded(day: second.dayNumber)

        #expect(model.state.dayNumber == 2)
        #expect(model.state.weekNumber == 1)
    }

    @Test("A day finishes the week only once the others are done")
    func onlyTheLastOutstandingDayEndsTheWeek() throws {
        #expect(!loaded(day: firstDayNumber).state.completesTheWeek)
        #expect(!loaded(day: lastDayNumber).state.completesTheWeek)

        loaded(day: firstDayNumber).completeRoutine()

        #expect(loaded(day: lastDayNumber).state.completesTheWeek)
    }

    @Test("A day number the plan does not have loads to an empty routine")
    func anAbsentDayIsStillLoaded() {
        let model = loaded(day: 99)

        #expect(model.state.isLoaded)
        #expect(model.state.routine.exercises.isEmpty)
    }

    // MARK: - Ticking

    @Test("Ticking an exercise marks it and leaves the others alone")
    func togglingMarksOneExercise() throws {
        let model = loaded(day: firstDayNumber)
        let first = try #require(model.state.routine.exercises.first)

        model.toggleExercise(at: first.position)

        #expect(model.state.routine.exercises[0].isCompleted)
        #expect(model.state.routine.exercises.dropFirst().allSatisfy { !$0.isCompleted })
    }

    @Test("Ticking is remembered after the screen is opened again")
    func togglingIsPersisted() throws {
        let dayNumber = firstDayNumber
        let model = loaded(day: dayNumber)
        let first = try #require(model.state.routine.exercises.first)
        model.toggleExercise(at: first.position)

        let reopened = loaded(day: dayNumber)

        #expect(reopened.state.routine.exercises[0].isCompleted)
    }

    @Test("Ticking every exercise finishes the routine")
    func tickingThemAllCompletesTheRoutine() throws {
        let model = loaded(day: firstDayNumber)
        #expect(!model.state.routine.isComplete)

        for exercise in model.state.routine.exercises {
            model.toggleExercise(at: exercise.position)
        }

        #expect(model.state.routine.isComplete)
    }

    // MARK: - Finishing and starting over

    @Test("Finishing the routine logs the numbers that were prescribed")
    func completingWritesThePrescriptionOntoBlankSets() throws {
        let model = loaded(day: firstDayNumber)

        model.completeRoutine()

        #expect(model.state.routine.isComplete)
        for exercise in model.state.routine.exercises {
            for set in exercise.sets {
                if let target = set.targetReps { #expect(set.actualReps == target) }
                if let target = set.targetSeconds { #expect(set.actualSeconds == target) }
            }
        }
    }

    @Test("Finishing the routine stops a running timer")
    func completingClearsTheTimer() throws {
        let model = loaded(day: firstDayNumber)
        model.startTimer(for: try hold(model))
        #expect(model.state.timer != nil)

        model.completeRoutine()

        #expect(model.state.timer == nil)
    }

    @Test("Starting over clears the ticks and the logged numbers")
    func clearingProgressLeavesNothingLogged() throws {
        let dayNumber = firstDayNumber
        let model = loaded(day: dayNumber)
        model.completeRoutine()

        model.clearProgress()

        #expect(!model.state.routine.isComplete)
        #expect(!model.state.routine.hasProgress)
        for exercise in model.state.routine.exercises {
            #expect(exercise.sets.allSatisfy { $0.actualReps == nil && $0.actualSeconds == nil })
        }
    }

    @Test("Starting over keeps the prescription it was given")
    func clearingProgressKeepsTheTargets() throws {
        let model = loaded(day: firstDayNumber)
        let before = model.state.routine.exercises.map { $0.sets.map(\.targetReps) }
        model.completeRoutine()

        model.clearProgress()

        #expect(model.state.routine.exercises.map { $0.sets.map(\.targetReps) } == before)
    }

    @Test("Starting over is remembered after the screen is opened again")
    func clearingProgressIsPersisted() throws {
        let dayNumber = firstDayNumber
        let model = loaded(day: dayNumber)
        model.completeRoutine()
        model.clearProgress()

        let reopened = loaded(day: dayNumber)

        #expect(!reopened.state.routine.isComplete)
    }

    // MARK: - Sets

    @Test("Adding a set appends one numbered after the last")
    func addingASetContinuesTheNumbering() throws {
        let model = loaded(day: firstDayNumber)
        let first = try #require(model.state.routine.exercises.first)
        let before = first.sets.count

        model.addSet(at: first.position)

        let sets = model.state.routine.exercises[0].sets
        #expect(sets.count == before + 1)
        #expect(sets.last?.setNumber == before + 1)
    }

    @Test("Deleting a set renumbers the ones that remain")
    func deletingASetRenumbersTheRest() throws {
        let model = loaded(day: firstDayNumber)
        let first = try #require(model.state.routine.exercises.first)
        let before = first.sets.count
        try #require(before > 1)

        model.deleteSet(numbered: 1, at: first.position)

        let sets = model.state.routine.exercises[0].sets
        #expect(sets.count == before - 1)
        #expect(sets.map(\.setNumber) == Array(1...(before - 1)))
    }

    @Test("An edited set keeps what was typed into it")
    func updatingASetIsKept() throws {
        let dayNumber = firstDayNumber
        let model = loaded(day: dayNumber)
        let first = try #require(model.state.routine.exercises.first)
        var edited = try #require(first.sets.first)
        edited.actualReps = 12
        edited.actualWeightKg = 20

        model.update(edited, at: first.position)

        let stored = try #require(loaded(day: dayNumber).state.routine.exercises[0].sets.first)
        #expect(stored.actualReps == 12)
        #expect(stored.actualWeightKg == 20)
    }

    @Test("A number typed into a set is stored as typed")
    func aTypedNumberKeepsItsProvenance() throws {
        let model = loaded(day: firstDayNumber)
        let first = try #require(model.state.routine.exercises.first)
        var typed = try #require(first.sets.first)
        typed.actualReps = 9

        model.update(typed, at: first.position)

        let stored = try #require(loaded(day: firstDayNumber).state.routine.exercises[0].sets.first)
        #expect(stored.actualReps == 9)
        #expect(stored.actualOrigin == .typed)
    }

    // MARK: - Timer

    @Test("Starting a timer runs it against the exercise it was started for")
    func startingATimerRunsForThatExercise() throws {
        let model = loaded(day: firstDayNumber)
        let plank = try hold(model)

        model.startTimer(for: plank)

        let timer = try #require(model.state.timer)
        #expect(timer.position == plank.position)
        #expect(timer.isRunning)
    }

    // The pause between its sets is the rest's to count. A second clock over
    // the same minutes would time nothing and log nothing, so there is none.
    @Test("A movement counted in reps has no countdown to start")
    func repsHaveNoCountdown() throws {
        let model = loaded(day: firstDayNumber)
        let squat = try #require(model.state.routine.exercises.first { $0.measure != .duration })

        model.startTimer(for: squat)

        #expect(model.state.timer == nil)
    }

    @Test("Asking a movement counted in reps for a countdown leaves a running one alone")
    func repsDoNotTakeTheTimer() throws {
        let model = loaded(day: firstDayNumber)
        let plank = try hold(model)
        let squat = try #require(model.state.routine.exercises.first { $0.measure != .duration })
        model.startTimer(for: plank)

        model.startTimer(for: squat)

        #expect(model.state.timer?.position == plank.position)
    }

    @Test("Pausing holds the time and resuming sets it going again")
    func pausingAndResuming() throws {
        let model = loaded(day: firstDayNumber)
        model.startTimer(for: try hold(model))

        model.pauseTimer()
        #expect(model.state.timer?.isRunning == false)

        model.resumeTimer()
        #expect(model.state.timer?.isRunning == true)
    }

    @Test("Resetting returns to the top of the interval without leaving it")
    func resettingKeepsTheTimer() throws {
        let model = loaded(day: firstDayNumber)
        model.startTimer(for: try hold(model))
        let total = try #require(model.state.timer).totalSeconds

        model.resetTimer()

        let timer = try #require(model.state.timer)
        #expect(timer.remainingSeconds == total)
        #expect(!timer.isRunning)
    }

    @Test("Stopping takes the timer away")
    func stoppingClearsTheTimer() throws {
        let model = loaded(day: firstDayNumber)
        model.startTimer(for: try hold(model))
        #expect(model.state.timer != nil)

        model.stopTimer()

        #expect(model.state.timer == nil)
    }

    @Test("Resuming when nothing is running does not invent a timer")
    func resumingWithoutATimerDoesNothing() throws {
        let model = loaded(day: firstDayNumber)

        model.resumeTimer()

        #expect(model.state.timer == nil)
    }

    // MARK: - Video

    @Test("Opening a tutorial closes the one already open")
    func onlyOneTutorialIsOpen() throws {
        let model = loaded(day: firstDayNumber)
        let exercises = model.state.routine.exercises
        try #require(exercises.count > 1)

        model.toggleVideo(at: exercises[0].position)
        #expect(model.state.expandedVideo?.isOn(exercises[0]) == true)

        model.toggleVideo(at: exercises[1].position)
        #expect(model.state.expandedVideo?.isOn(exercises[1]) == true)
    }

    @Test("Tapping the open tutorial again closes it")
    func aSecondTapClosesTheTutorial() throws {
        let model = loaded(day: firstDayNumber)
        let first = try #require(model.state.routine.exercises.first)

        model.toggleVideo(at: first.position)
        model.toggleVideo(at: first.position)

        #expect(model.state.expandedVideo == nil)
    }

    @Test("A guidance request names the exercise, not its place in the day")
    func guidanceIsFoundByKey() throws {
        let model = loaded(day: firstDayNumber)
        let second = try #require(model.state.routine.exercises.last)

        model.showHowTo(key: "plank")

        #expect(model.state.scrollToPosition == second.position)
        #expect((model.state.expandedHowTo ?? model.state.expandedVideo)?.isOn(second) == true)
    }

    @Test("A guidance note opens the sheet on the exercises and the reasons otherwise")
    func aGuidanceNoteOpensTheSheetOnTheExercises() {
        let model = loaded(day: firstDayNumber)

        model.openExercisePicker()

        #expect(model.state.isShowingAdjustSheet)
        #expect(model.state.isPickingExercise)

        model.dismissAdjustSheet()
        model.openAdjustSheet()

        #expect(model.state.isShowingAdjustSheet)
        #expect(!model.state.isPickingExercise)
    }

    @Test("A guidance request for an exercise the day no longer shows does nothing")
    func guidanceForAnAbsentExerciseDoesNothing() {
        let model = loaded(day: firstDayNumber)

        model.showHowTo(key: "barbell_bench_press")

        #expect(model.state.expandedHowTo == nil)
        #expect(model.state.expandedVideo == nil)
        #expect(model.state.scrollToPosition == nil)
    }

    // MARK: - A tutorial and the movement it was opened on

    private func substituted(_ model: RoutineDetailModel, for exercise: ExerciseUi) throws -> ExerciseUi {
        try fixture.replace(exerciseID: try #require(exercise.exerciseID))
        model.load()
        let standing = try #require(
            model.state.routine.exercises.first { $0.position == exercise.position }
        )
        try #require(standing.exerciseID != exercise.exerciseID)
        return standing
    }

    @Test("Undoing a substitution takes the withdrawn movement's tutorial with it")
    func undoingASubstitutionClosesItsTutorial() throws {
        let model = loaded(day: firstDayNumber)
        let plank = try #require(model.state.routine.exercises.last)
        let substitute = try substituted(model, for: plank)
        model.toggleVideo(at: substitute.position)
        try #require(model.state.expandedVideo != nil)

        model.undoAdjustment()

        #expect(model.state.expandedVideo == nil)
        #expect(model.state.expandedHowTo == nil)
    }

    @Test("Any reload that finds another movement at the position closes the tutorial")
    func aReplacedMovementLosesItsTutorial() throws {
        let model = loaded(day: firstDayNumber)
        let plank = try #require(model.state.routine.exercises.last)
        model.toggleHowTo(at: plank.position)
        try #require(model.state.expandedHowTo != nil)

        _ = try substituted(model, for: plank)

        #expect(model.state.expandedHowTo == nil)
        #expect(model.state.expandedVideo == nil)
    }

    @Test("The restored movement's own tutorial still opens afterwards")
    func theRestoredMovementsTutorialStillOpens() throws {
        let model = loaded(day: firstDayNumber)
        let plank = try #require(model.state.routine.exercises.last)
        let substitute = try substituted(model, for: plank)
        model.toggleVideo(at: substitute.position)
        model.undoAdjustment()
        let restored = try #require(
            model.state.routine.exercises.first { $0.position == plank.position }
        )

        model.toggleVideo(at: restored.position)

        #expect(model.state.expandedVideo?.isOn(restored) == true)
    }

    // The guard on the fix above: a reload that replaces nothing must not close
    // a tutorial somebody left open.
    @Test("A reload leaves a tutorial on the movement that stayed put open")
    func aReloadKeepsATutorialThatStillBelongs() throws {
        let model = loaded(day: firstDayNumber)
        let first = try #require(model.state.routine.exercises.first)
        model.toggleHowTo(at: first.position)

        model.load()

        #expect(model.state.expandedHowTo?.isOn(first) == true)
    }

    @Test("Leaving the screen stops the clock advancing")
    func theScreenGoingAwayStopsTheTimer() async throws {
        let model = loaded(day: firstDayNumber)
        model.startTimer(for: try hold(model))
        model.screenWentAway()
        let atRest = try #require(model.state.timer).remainingSeconds

        try? await Task.sleep(for: .milliseconds(1200))

        #expect(model.state.timer?.remainingSeconds == atRest)
    }

    // MARK: - Minutes

    // One estimate for the header, the plan card and the per-exercise minutes,
    // adjusted or not: a stale stored duration is never what the screen shows.
    @Test("The header and the plan card agree on the minutes")
    func theHeaderAndThePlanCardAgreeOnTheMinutes() throws {
        let plan = try #require(try dependencies.store.plan(for: userID, weekNumber: 1))
        let profile = try #require(try dependencies.store.currentUser())
        let day = try storedDay(firstDayNumber)
        let card = try #require(
            WeeklyPlanModel.state(for: plan).deriving(user: profile, catalog: dependencies.catalog)
                .days.first { $0.day.id == day.id }?.derived
        )

        let model = loaded(day: firstDayNumber)

        let header = try #require(model.state.totalMinutes)
        #expect(header == card.minutes)
        #expect(header == day.remainingMinutes(profile, dependencies.catalog))
        #expect(header != day.duration)
        #expect(model.state.routine.exercises.map(\.minutes) != day.visibleExercises.map(\.durationMinutes))
    }

    // Each hold of a movement done in several is timed for itself: the
    // countdown is one set long, not the minutes of the whole block.
    @Test("A hold of several sets is timed one set at a time")
    func severalHoldsAreTimedOneAtATime() throws {
        let model = loaded(day: firstDayNumber)
        let plank = try hold(model)
        try #require(plank.sets.count > 1)

        model.startTimer(for: plank)

        let timer = try #require(model.state.timer)
        #expect(timer.totalSeconds == plank.sets[0].targetSeconds)
        #expect(timer.setNumber == 1)
        #expect(timer.totalSeconds < plank.minutes * 60)
    }

    // Ticking the set that was held puts the button back for the next one.
    @Test("Ticking the set being held ends its countdown and the next times the next set")
    func tickingTheHeldSetMakesWayForTheNext() throws {
        let model = loaded(day: firstDayNumber)
        let plank = try hold(model)
        model.startTimer(for: plank)

        var held = plank.sets[0]
        held.isCompleted = true
        model.update(held, at: plank.position)
        #expect(model.state.timer == nil)

        model.startTimer(for: try hold(model))
        #expect(model.state.timer?.setNumber == 2)
        model.stopTimer()
        model.screenWentAway()
    }
}
