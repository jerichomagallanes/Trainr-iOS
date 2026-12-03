import Foundation
import Testing
@testable import Trainr

@Suite("Routine editing")
struct RoutineUiTests {

    private func set(_ number: Int, reps: Int? = 10, weight: Double? = 20) -> ExerciseSet {
        ExerciseSet(setNumber: number, targetReps: reps, targetWeightKg: weight)
    }

    private func routine(sets: [ExerciseSet] = []) -> RoutineUi {
        RoutineUi(
            title: "Full Body",
            exercises: [
                ExerciseUi(
                    position: 1, name: "Goblet Squat", description: "", minutes: 10,
                    measure: .weightAndReps, sets: sets
                ),
                ExerciseUi(
                    position: 2, name: "Plank", description: "", minutes: 5,
                    measure: .duration
                )
            ]
        )
    }

    // Every set of a movement ticked, one at a time, the way the screen does it.
    private func tickingEverySet(of routine: RoutineUi, at position: Int) -> RoutineUi {
        let sets = routine.exercises.first { $0.position == position }?.sets ?? []
        return sets.reduce(routine) { current, set in
            var ticked = set
            ticked.isCompleted = true
            return current.updating(ticked, at: position)
        }
    }

    @Test("Logging the rest as prescribed writes the prescription onto blank sets")
    func loggingAsPrescribedFillsWhatWasAskedFor() {
        let logged = routine(sets: [set(1), set(2)]).completingAll()
        let exercise = logged.exercises[0]

        #expect(exercise.isCompleted)
        #expect(exercise.sets.allSatisfy { $0.actualReps == 10 && $0.actualWeightKg == 20 })
        #expect(exercise.sets.allSatisfy { $0.isCompleted })
    }

    @Test("An exercise is finished exactly when its sets are")
    func completionFollowsTheSets() {
        let start = routine(sets: [set(1), set(2)])

        var first = start.exercises[0].sets[0]
        first.isCompleted = true
        let half = start.updating(first, at: 1)
        #expect(!half.exercises[0].isCompleted)

        var second = half.exercises[0].sets[1]
        second.isCompleted = true
        let whole = half.updating(second, at: 1)
        #expect(whole.exercises[0].isCompleted)

        #expect(!whole.addingSet(at: 1).exercises[0].isCompleted)
    }

    @Test("A new set repeats the last one's target")
    func addingRepeatsTheLastTarget() {
        let added = routine(sets: [set(1, reps: 8, weight: 30)]).addingSet(at: 1)
        let sets = added.exercises[0].sets

        #expect(sets.count == 2)
        #expect(sets[1].setNumber == 2)
        #expect(sets[1].targetReps == 8)
        #expect(sets[1].targetWeightKg == 30)
        #expect(sets[1].actualReps == nil)
    }

    @Test("Deleting a set renumbers the rest so the table never shows 1, 3")
    func deletingRenumbers() {
        let start = routine(sets: [set(1), set(2), set(3)])
        let left = start.removingSet(numbered: 2, at: 1).exercises[0].sets

        #expect(left.map(\.setNumber) == [1, 2])
    }

    @Test("Starting over clears the logs and leaves the prescription")
    func clearingKeepsTheTargets() {
        let done = routine(sets: [set(1), set(2)]).completingAll()
        #expect(done.hasProgress)

        let cleared = done.clearingProgress()
        #expect(!cleared.hasProgress)
        #expect(!cleared.exercises[0].isCompleted)
        #expect(cleared.exercises[0].sets.allSatisfy { $0.actualReps == nil })
        #expect(cleared.exercises[0].sets.allSatisfy { $0.targetReps == 10 })
    }

    @Test("A session nobody has touched has nothing to undo")
    func untouchedHasNoProgress() {
        #expect(!routine(sets: [set(1)]).hasProgress)
    }

    @Test("Percentage and total minutes read off the exercises")
    func summariesAreDerived() {
        let start = routine(sets: [set(1)])
        #expect(start.totalMinutes == 15)
        #expect(start.completionPercentage == 0)
        #expect(tickingEverySet(of: start, at: 1).completionPercentage == 50)
        #expect(start.completingAll().isComplete)
    }

    // MARK: - Where a number came from

    private func origins(_ routine: RoutineUi) -> [ActualOrigin] {
        routine.exercises[0].sets.map(\.actualOrigin)
    }

    private func firstSet(_ routine: RoutineUi) -> ExerciseSet {
        routine.exercises[0].sets[0]
    }

    @Test("Typing a number marks the set as typed")
    func typingIsRecordedAsTyped() {
        let start = routine(sets: [set(1), set(2)])
        var typed = firstSet(start)
        typed.actualReps = 9

        #expect(origins(start.updating(typed, at: 1)) == [.typed, .none])
    }

    @Test("Logging as prescribed confirms the targets it filled in")
    func loggingAsPrescribedConfirmsTheTarget() {
        let logged = routine(sets: [set(1), set(2)]).completingAll()

        #expect(origins(logged) == [.confirmedTarget, .confirmedTarget])
    }

    @Test("A typed number keeps its origin when the rest is logged as prescribed")
    func loggingAsPrescribedLeavesATypedNumberTyped() {
        let start = routine(sets: [set(1), set(2)])
        var typed = firstSet(start)
        typed.actualReps = 9

        let logged = start.updating(typed, at: 1).completingAll()

        #expect(origins(logged) == [.typed, .confirmedTarget])
        #expect(firstSet(logged).actualReps == 9)
    }

    @Test("Blanking every number leaves no origin")
    func blankingClearsTheOrigin() {
        let start = routine(sets: [set(1), set(2)])
        var typed = firstSet(start)
        typed.actualReps = 9

        let blanked = start.updating(typed, at: 1).updating(firstSet(start), at: 1)

        #expect(origins(blanked) == [.none, .none])
    }

    @Test("Un-ticking and ticking a set again keeps its numbers and where they came from")
    func cyclingTheCheckmarkKeepsTheOrigin() {
        let start = routine(sets: [set(1), set(2)])
        var typed = firstSet(start)
        typed.actualReps = 9
        var ticked = typed
        ticked.isCompleted = true

        let cycled = start.updating(typed, at: 1)
            .updating(ticked, at: 1)
            .updating(typed, at: 1)
            .updating(ticked, at: 1)

        #expect(origins(cycled) == [.typed, .none])
        #expect(firstSet(cycled).actualReps == 9)
        #expect(firstSet(cycled).isCompleted)
    }

    @Test("Starting over clears every origin")
    func clearingProgressClearsTheOrigins() {
        let logged = routine(sets: [set(1), set(2)]).completingAll()

        #expect(origins(logged.clearingProgress()) == [.none, .none])
    }

    @Test("The exercise counts ignore the ones left out of today's session")
    func exerciseCountsFollowThePlannedSets() {
        var omitted = set(1)
        omitted.omittedBy = UUID()
        let routine = tickingEverySet(of: RoutineUi(
            title: "Full Body",
            exercises: [
                ExerciseUi(position: 1, name: "A", description: "", minutes: 5, sets: [set(1)]),
                ExerciseUi(position: 2, name: "B", description: "", minutes: 5, sets: [omitted]),
                ExerciseUi(position: 3, name: "C", description: "", minutes: 5, sets: [set(1)])
            ]
        ), at: 1)

        #expect(routine.plannedExerciseCount == 2)
        #expect(routine.performedExerciseCount == 1)
    }

    @Test("A week ends when every other day is already done")
    func lastOutstandingDayEndsTheWeek() {
        let counted = [true, false, true]

        #expect(RoutineDetailModel.completesTheWeek(counted, dayNumber: 2))
        #expect(!RoutineDetailModel.completesTheWeek(counted, dayNumber: 1))
    }

    // A day closed early with nothing logged is not a day of training, so it
    // cannot be what the week is celebrated for.
    @Test("A day closed with nothing performed leaves the week open")
    func aDayClosedWithNothingPerformedLeavesTheWeekOpen() {
        var closedEarly = WorkoutDay(
            dayNumber: 1, title: "A", status: .completed, duration: 45, exerciseCount: 3,
            exercises: [WorkoutExercise(name: "Movement")]
        )
        let trained = WorkoutDay(
            dayNumber: 5, title: "C", status: .completed, duration: 45, exerciseCount: 3,
            exercises: [WorkoutExercise(name: "Movement", isCompleted: true)]
        )

        #expect(!RoutineDetailModel.completesTheWeek(
            [closedEarly, trained].map(\.countsAsCompleted), dayNumber: 2
        ))

        closedEarly.exercises[0].sets = [ExerciseSet(setNumber: 1, isCompleted: true)]
        #expect(RoutineDetailModel.completesTheWeek(
            [closedEarly, trained].map(\.countsAsCompleted), dayNumber: 2
        ))
    }

    // MARK: - What the strip under the top bar counts

    private func tick(_ routine: RoutineUi, set number: Int, at position: Int) -> RoutineUi {
        guard var set = routine.exercises.first(where: { $0.position == position })?
            .sets.first(where: { $0.setNumber == number })
        else { return routine }
        set.isCompleted = true
        return routine.updating(set, at: position)
    }

    @Test("The sets count what is ticked out of what is planned")
    func theSetsCountTicksOutOfThePlan() {
        let start = routine(sets: [set(1), set(2), set(3)])
        #expect(start.plannedSetCount == 3)
        #expect(start.tickedSetCount == 0)

        let one = tick(start, set: 2, at: 1)
        #expect(one.tickedSetCount == 1)
        #expect(one.untickedSetCount == 2)
    }

    // Ticked with nothing typed is done as prescribed, so the prescription is
    // what was lifted.
    @Test("Volume is weight times reps over the ticked sets, typed or prescribed")
    func volumeCountsTheTickedSets() {
        var typed = set(2)
        typed.actualWeightKg = 25
        typed.actualReps = 8
        let start = routine(sets: [set(1), typed, set(3)])

        #expect(start.volumeKg == 0)
        let ticked = tick(tick(start, set: 1, at: 1), set: 2, at: 1)
        #expect(ticked.volumeKg == 20 * 10 + 25 * 8)
    }

    @Test("Sets with nothing to lift add no volume")
    func unweightedSetsAddNoVolume() {
        let bodyweight = RoutineUi(
            title: "Core",
            exercises: [
                ExerciseUi(
                    position: 1, name: "Push-up", description: "", minutes: 5, measure: .reps,
                    sets: [ExerciseSet(setNumber: 1, targetReps: 12, isCompleted: true)]
                ),
                ExerciseUi(
                    position: 2, name: "Plank", description: "", minutes: 5, measure: .duration,
                    sets: [ExerciseSet(setNumber: 1, targetSeconds: 45, isCompleted: true)]
                ),
                ExerciseUi(
                    position: 3, name: "Goblet Squat", description: "", minutes: 5,
                    measure: .weightAndReps,
                    sets: [ExerciseSet(setNumber: 1, targetReps: 10, isCompleted: true)]
                )
            ]
        )

        #expect(bodyweight.volumeKg == 0)
        #expect(bodyweight.tickedSetCount == 3)
    }
}
