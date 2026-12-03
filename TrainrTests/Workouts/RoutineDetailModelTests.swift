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

    @Test("Ticking every set of an exercise finishes it and leaves the others alone")
    func tickingMarksOneExercise() throws {
        let model = loaded(day: firstDayNumber)
        let first = try #require(model.state.routine.exercises.first)

        model.tickEverySet(at: first.position)

        #expect(model.state.routine.exercises[0].isCompleted)
        #expect(model.state.routine.exercises.dropFirst().allSatisfy { !$0.isCompleted })
    }

    @Test("Ticking is remembered after the screen is opened again")
    func togglingIsPersisted() throws {
        let dayNumber = firstDayNumber
        let model = loaded(day: dayNumber)
        let first = try #require(model.state.routine.exercises.first)
        model.tickEverySet(at: first.position)
        model.screenWentAway()

        let reopened = loaded(day: dayNumber)

        #expect(reopened.state.routine.exercises[0].isCompleted)
    }

    @Test("Ticking every exercise finishes the routine")
    func tickingThemAllCompletesTheRoutine() throws {
        let model = loaded(day: firstDayNumber)
        #expect(!model.state.routine.isComplete)

        for exercise in model.state.routine.exercises {
            model.tickEverySet(at: exercise.position)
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

    @Test("Finishing the routine ends a running rest")
    func completingEndsTheRest() throws {
        let model = loaded(day: firstDayNumber)
        var set = try #require(model.state.routine.exercises.first?.sets.first)
        set.isCompleted = true
        model.update(set, at: 1)
        #expect(model.state.rest != nil)

        model.completeRoutine()

        #expect(model.state.rest == nil)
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

    // MARK: - The exercise page

    @Test("Tapping a movement opens its own page")
    func tappingAMovementOpensItsPage() throws {
        let model = loaded(day: firstDayNumber)
        let first = try #require(model.state.routine.exercises.first)

        model.showHowTo(at: first.position)

        #expect(model.state.detailKey == first.exerciseKey)
        model.dismissDetail()
        #expect(model.state.detailKey == nil)
    }

    @Test("A guidance request names the exercise, not its place in the day")
    func guidanceIsFoundByKey() throws {
        let model = loaded(day: firstDayNumber)
        let second = try #require(model.state.routine.exercises.last)
        model.openAdjustSheet()

        model.showHowTo(key: "plank")

        #expect(model.state.detailKey == second.exerciseKey)
        #expect(!model.state.isShowingAdjustSheet)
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

        #expect(model.state.detailKey == nil)
    }

    // MARK: - A page and the movement it was opened on

    private func substituted(_ model: RoutineDetailModel, for exercise: ExerciseUi) throws -> ExerciseUi {
        try fixture.replace(exerciseID: try #require(exercise.exerciseID))
        model.load()
        let standing = try #require(
            model.state.routine.exercises.first { $0.position == exercise.position }
        )
        try #require(standing.exerciseID != exercise.exerciseID)
        return standing
    }

    @Test("Undoing a substitution takes the withdrawn movement's page with it")
    func undoingASubstitutionClosesItsPage() throws {
        let model = loaded(day: firstDayNumber)
        let plank = try #require(model.state.routine.exercises.last)
        let substitute = try substituted(model, for: plank)
        model.showHowTo(at: substitute.position)
        try #require(model.state.detailKey != nil)

        model.undoAdjustment()

        #expect(model.state.detailKey == nil)
    }

    @Test("Any reload that takes the movement out of the day closes its page")
    func aReplacedMovementLosesItsPage() throws {
        let model = loaded(day: firstDayNumber)
        let plank = try #require(model.state.routine.exercises.last)
        model.showHowTo(at: plank.position)
        try #require(model.state.detailKey == plank.exerciseKey)

        _ = try substituted(model, for: plank)

        #expect(model.state.detailKey == nil)
    }

    @Test("The restored movement's own page still opens afterwards")
    func theRestoredMovementsPageStillOpens() throws {
        let model = loaded(day: firstDayNumber)
        let plank = try #require(model.state.routine.exercises.last)
        let substitute = try substituted(model, for: plank)
        model.showHowTo(at: substitute.position)
        model.undoAdjustment()
        let restored = try #require(
            model.state.routine.exercises.first { $0.position == plank.position }
        )

        model.showHowTo(at: restored.position)

        #expect(model.state.detailKey == restored.exerciseKey)
    }

    // The guard on the fix above: a reload that replaces nothing must not close
    // a page somebody left open.
    @Test("A reload leaves the page of a movement that stayed put open")
    func aReloadKeepsAPageThatStillBelongs() throws {
        let model = loaded(day: firstDayNumber)
        let first = try #require(model.state.routine.exercises.first)
        model.showHowTo(at: first.position)

        model.load()

        #expect(model.state.detailKey == first.exerciseKey)
    }

    @Test("Leaving the screen stops the rest counting")
    func theScreenGoingAwayStopsTheRest() async throws {
        let model = loaded(day: firstDayNumber)
        var set = try #require(model.state.routine.exercises.first?.sets.first)
        set.isCompleted = true
        model.update(set, at: 1)
        model.screenWentAway()
        let atRest = try #require(model.state.rest).remainingSeconds

        try? await Task.sleep(for: .milliseconds(1200))

        #expect(model.state.rest?.remainingSeconds == atRest)
    }
}
