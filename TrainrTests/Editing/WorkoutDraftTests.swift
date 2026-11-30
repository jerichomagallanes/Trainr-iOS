import Foundation
import Testing
@testable import Trainr

@Suite("A workout while it is being edited")
struct WorkoutDraftTests {

    private let bench = planned("barbell_bench_press", sets: 3, weightKg: 60)
    private let pushUp = planned("push_up", sets: 3, reps: 12)
    private let plank = planned("plank", sets: 2, seconds: 45)
    private let squat = planned("barbell_squat", sets: 3, weightKg: 100)

    // Built once: a day has an identity of its own from the moment it is
    // made, so two made from the same movements are not the same day.
    private let day: WorkoutDay
    private let draft: WorkoutDraft

    init() {
        day = testDay([bench, pushUp, plank])
        draft = WorkoutDraft(day)
    }

    private func keys(_ draft: WorkoutDraft) -> [String] { draft.exercises.map(\.exercise.exerciseKey) }

    @Test("A movement is in a workout once")
    func aMovementIsThereOnce() {
        let added = draft.adding([squat, bench, squat])

        #expect(keys(added) == ["barbell_bench_press", "push_up", "plank", "barbell_squat"])
    }

    @Test("A workout stops taking movements at its limit")
    func theLimitHolds() {
        let many = (1...30).map { index -> WorkoutExercise in
            var movement = squat
            movement.id = UUID()
            movement.exerciseKey = "movement_\(index)"
            return movement
        }

        let full = WorkoutDraft(dayNumber: 1).adding(many)

        #expect(full.exercises.count == WorkoutDraft.maxExercises)
        #expect(!full.canTakeAnotherExercise)
    }

    @Test("A replacement takes the place of what it replaced")
    func aReplacementKeepsThePlace() {
        let replaced = draft.replacing(pushUp.id, with: squat)

        #expect(keys(replaced) == ["barbell_bench_press", "barbell_squat", "plank"])
        #expect(draft.replacing(pushUp.id, with: bench) == draft)
    }

    // Logged work is never touched: the movement it was logged against cannot
    // be swapped or taken away from under it.
    @Test("A movement with a logged set can be neither replaced nor removed")
    func loggedWorkIsNeverTouched() {
        let begun = planned("barbell_bench_press", sets: 3, performed: 1)
        let started = WorkoutDraft(testDay([begun, pushUp]))

        #expect(started.exercises[0].isLocked)
        #expect(started.replacing(begun.id, with: squat) == started)
        #expect(started.removing(begun.id) == started)
        #expect(keys(started.removing(pushUp.id)) == ["barbell_bench_press"])
    }

    @Test("Moving changes the order and nothing else")
    func movingReorders() {
        #expect(keys(draft.moving(from: 2, to: 0)) == ["plank", "barbell_bench_press", "push_up"])
        #expect(draft.moving(from: 0, to: 9) == draft)
    }

    @Test("A new set asks what the last one asked")
    func aNewSetCopiesTheLast() {
        let grown = draft.addingSet(to: bench.id).exercises[0].exercise.sets

        #expect(grown.count == 4)
        #expect(grown[3].setNumber == 4)
        #expect(grown[3].targetReps == 8)
        #expect(grown[3].targetWeightKg == 60)
        #expect(!bench.sets.map(\.id).contains(grown[3].id))
    }

    @Test("A movement stops taking sets at its limit")
    func setsStopAtTheLimit() {
        let full = (1...20).reduce(draft) { grown, _ in grown.addingSet(to: pushUp.id) }

        #expect(full.exercises[1].exercise.sets.count == WorkoutDraft.maxSets)
    }

    @Test("Removing a set closes the gap in the numbers")
    func removingRenumbers() {
        let shrunk = draft.removingSet(2, from: pushUp.id)

        #expect(shrunk.exercises[1].exercise.sets.map(\.setNumber) == [1, 2])
    }

    @Test("The last set and a logged set both stay")
    func someSetsStay() {
        let one = planned("push_up", sets: 1)
        let single = WorkoutDraft(testDay([one]))
        #expect(single.removingSet(1, from: one.id) == single)

        let begun = planned("push_up", sets: 3, performed: 1)
        let started = WorkoutDraft(testDay([begun]))
        #expect(started.removingSet(1, from: begun.id) == started)
        #expect(started.removingSet(3, from: begun.id).exercises[0].exercise.sets.count == 2)
    }

    @Test("A logged set's targets are not rewritten")
    func loggedTargetsStand() {
        let begun = planned("barbell_bench_press", sets: 2, performed: 1, weightKg: 60)
        let started = WorkoutDraft(testDay([begun]))

        #expect(started.retargeting(1, of: begun.id, reps: 5, weightKg: 80) == started)
        let later = started.retargeting(2, of: begun.id, reps: 5, weightKg: 80)
        #expect(later.exercises[0].exercise.sets[1].targetWeightKg == 80)
    }

    @Test("A set keeps only the targets its measure has")
    func targetsFollowTheMeasure() {
        let timed = draft.retargeting(1, of: plank.id, reps: 9, weightKg: 9, seconds: 60)
            .exercises[2].exercise.sets[0]

        #expect(timed.targetSeconds == 60)
        #expect(timed.targetReps == nil)
        #expect(timed.targetWeightKg == nil)
    }

    // Reps the client typed are the ones the load comes back to; a weight
    // alone says nothing about reps.
    @Test("Reps are the client's once they type them for every set")
    func typedRepsArePinned() {
        let weightOnly = draft.retargeting(1, of: bench.id, reps: 8, weightKg: 70)
        #expect(weightOnly.day(from: day, fallbackTitle: "Workout").exercises[0].pinnedReps == nil)

        let fives = (1...3).reduce(draft) { $0.retargeting($1, of: bench.id, reps: 5, weightKg: 80) }
        #expect(fives.day(from: day, fallbackTitle: "Workout").exercises[0].pinnedReps == 5)

        let pyramid = fives.retargeting(3, of: bench.id, reps: 3, weightKg: 90)
        #expect(pyramid.day(from: day, fallbackTitle: "Workout").exercises[0].pinnedReps == nil)
    }

    @Test("The stored day keeps everything the editor does not own")
    func theStoredDayIsKept() {
        var stored = testDay([bench, pushUp, plank])
        stored.status = .inProgress
        let saved = WorkoutDraft(stored).renamed("  Push day  ").moving(from: 0, to: 2)
            .day(from: stored, fallbackTitle: "Workout")

        #expect(saved.id == stored.id)
        #expect(saved.status == .inProgress)
        #expect(saved.title == "Push day")
        #expect(saved.exercises.map(\.id) == [pushUp.id, plank.id, bench.id])
    }

    @Test("A workout nobody named takes the name it is offered")
    func anUnnamedWorkoutIsNamed() {
        let built = WorkoutDraft(dayNumber: 3).adding([squat]).day(from: nil, fallbackTitle: "Legs")

        #expect(built.dayNumber == 3)
        #expect(built.title == "Legs")
    }

    @Test("A finished movement that gains a set is no longer finished")
    func aGrownMovementIsNotFinished() {
        var finished = planned("push_up", sets: 2, performed: 2)
        finished.isCompleted = true
        let started = WorkoutDraft(testDay([finished]))

        #expect(started.day(from: nil, fallbackTitle: "Workout").exercises[0].isCompleted)
        #expect(!started.addingSet(to: finished.id).day(from: nil, fallbackTitle: "Workout")
            .exercises[0].isCompleted)
    }

    @Test("An empty workout, or a set with no amount, cannot be saved")
    func whatCannotBeSaved() {
        #expect(!WorkoutDraft(dayNumber: 1).canBeSaved)
        #expect(draft.canBeSaved)
        #expect(!draft.retargeting(1, of: pushUp.id, reps: nil).canBeSaved)
        #expect(draft.retargeting(1, of: bench.id, reps: 8, weightKg: nil).canBeSaved)
    }

    private func groups(_ draft: WorkoutDraft) -> [Int?] { draft.exercises.map(\.exercise.supersetGroup) }

    @Test("Rest is what was chosen, and zero means none")
    func restIsChosen() {
        #expect(draft.resting(pushUp.id, seconds: 75).exercises[1].exercise.restTime == 75)
        #expect(draft.resting(pushUp.id, seconds: 0).exercises[1].exercise.restTime == 0)
        #expect(draft.resting(pushUp.id, seconds: 9_999).exercises[1].exercise.restTime
            == WorkoutDraft.maxRestSeconds)
    }

    // The movement that was chosen comes to sit under the one it was chosen for.
    @Test("A superset puts the two movements together")
    func aSupersetSitsTogether() {
        let paired = draft.pairing(bench.id, with: plank.id)

        #expect(keys(paired) == ["barbell_bench_press", "plank", "push_up"])
        #expect(groups(paired) == [1, 1, nil])
    }

    @Test("Joining a movement already in a superset joins that superset")
    func joiningJoins() {
        let four = draft.adding([squat])
        let pair = four.pairing(pushUp.id, with: plank.id)

        let three = pair.pairing(squat.id, with: pushUp.id)

        #expect(keys(three) == ["barbell_bench_press", "push_up", "plank", "barbell_squat"])
        #expect(groups(three) == [nil, 1, 1, 1])
    }

    @Test("A superset of one is not a superset")
    func aLoneSupersetDissolves() {
        let paired = draft.pairing(bench.id, with: plank.id)

        #expect(groups(paired.unpairing(plank.id)) == [nil, nil, nil])
        #expect(groups(paired.removing(plank.id)) == [nil, nil])
    }

    @Test("A replacement stands in the superset of what it replaced")
    func aReplacementKeepsTheSuperset() {
        let paired = draft.pairing(bench.id, with: plank.id)

        let replaced = paired.replacing(plank.id, with: squat)

        #expect(keys(replaced) == ["barbell_bench_press", "barbell_squat", "push_up"])
        #expect(groups(replaced) == [1, 1, nil])
    }

    @Test("A movement cannot be superset with itself")
    func notWithItself() {
        #expect(draft.pairing(plank.id, with: plank.id) == draft)
    }
}
