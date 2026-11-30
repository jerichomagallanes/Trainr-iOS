import Foundation
import Testing
@testable import Trainr

@Suite("The week after one the client shaped by hand")
struct CustomWeekProgressionTests {

    private let progression = CustomWeekProgression(catalog: testCatalog)

    // Muscle gain, intermediate: a compound's own window is 6-10.
    private let lifter = testUser()
    private static let week = 7 * 86_400.0

    private func week(_ number: Int, _ days: [WorkoutDay]) -> WeeklyPlan {
        WeeklyPlan(
            userID: lifter.id, weekNumber: number, title: "My split",
            startDate: Date(timeIntervalSince1970: Double(number - 1) * Self.week),
            workoutDays: days, origin: .custom
        )
    }

    private func day(_ number: Int, _ title: String, _ exercises: [WorkoutExercise]) -> WorkoutDay {
        WorkoutDay(
            dayNumber: number, title: title, duration: 0,
            exerciseCount: exercises.count, exercises: exercises
        )
    }

    private func lift(
        _ key: String, sets: Int, reps: Int, kg: Double?, pinned: Int? = nil
    ) -> WorkoutExercise {
        var exercise = planned(key, sets: sets, reps: reps, weightKg: kg)
        exercise.pinnedReps = pinned
        return exercise
    }

    private func next(
        after newestFirst: [WeeklyPlan], user: UserProfile? = nil
    ) -> WeeklyPlan {
        let latest = newestFirst[0]
        return progression.next(
            after: latest,
            request: PlanRequest(
                user: user ?? lifter, weekNumber: latest.weekNumber + 1,
                startDate: Date(timeIntervalSince1970: Double(latest.weekNumber) * Self.week),
                history: newestFirst
            )
        )
    }

    // The promise the editor makes: what you change stays changed.
    @Test("Every workout, movement and set count comes back as the client left it")
    func theShapeComesBack() {
        let built = week(1, [
            day(2, "Push", [
                lift("barbell_bench_press", sets: 5, reps: 8, kg: 60),
                lift("push_up", sets: 2, reps: 15, kg: nil),
                planned("plank", sets: 4, seconds: 45)
            ]).finished(),
            day(5, "Legs", [lift("barbell_squat", sets: 6, reps: 6, kg: 100)]).finished()
        ])

        let after = next(after: [built])

        #expect(after.origin == .custom)
        #expect(after.weekNumber == 2)
        #expect(after.workoutDays.map(\.dayNumber) == [2, 5])
        #expect(after.workoutDays.map(\.title) == ["Push", "Legs"])
        #expect(after.workoutDays[0].exercises.map(\.exerciseKey)
            == ["barbell_bench_press", "push_up", "plank"])
        #expect(after.workoutDays[0].exercises.map(\.sets.count) == [5, 2, 4])
        #expect(after.workoutDays[1].exercises.map(\.sets.count) == [6])
    }

    @Test("The new week holds nothing that was logged, under identities of its own")
    func nothingLoggedIsCarried() {
        let built = week(1, [day(1, "Push", [lift("barbell_bench_press", sets: 3, reps: 8, kg: 60)]).finished()])

        let after = next(after: [built])

        let copy = after.workoutDays[0]
        #expect(copy.id != built.workoutDays[0].id)
        #expect(copy.status == .notStarted)
        #expect(copy.exercises[0].isCompleted == false)
        #expect(copy.exercises[0].sets.allSatisfy { !$0.isCompleted && $0.actualReps == nil })
        #expect(Set(copy.exercises[0].sets.map(\.id))
            .isDisjoint(with: built.workoutDays[0].exercises[0].sets.map(\.id)))
    }

    // What Pro sells, for a week nobody at Trainr wrote: it still gets harder.
    @Test("A movement trained in full moves on")
    func aTrainedMovementMovesOn() {
        let after = next(after: [
            week(1, [day(1, "Push", [lift("barbell_bench_press", sets: 3, reps: 8, kg: 60)]).finished()])
        ])

        #expect(after.only.sets.map(\.targetReps) == [9, 9, 9])
        #expect(after.only.sets.map(\.targetWeightKg) == [60, 60, 60])
    }

    // Five reps is below every window general fitness has. Left to the goal,
    // the first week it progressed would put the movement on eights.
    @Test("Reps the client chose are where the load comes back to")
    func chosenRepsAreKept() {
        let generalist = testUser(goal: .generalFitness)
        let first = week(1, [
            day(1, "Push", [lift("barbell_bench_press", sets: 3, reps: 5, kg: 60, pinned: 5)]).finished()
        ])

        var second = next(after: [first], user: generalist)
        #expect(Set(second.only.sets.map(\.targetReps)) == [6])
        #expect(second.only.pinnedReps == 5)

        second.workoutDays = second.workoutDays.map { $0.finished() }
        let third = next(after: [second, first], user: generalist)

        #expect(Set(third.only.sets.map(\.targetReps)) == [5])
        #expect((third.only.sets[0].targetWeightKg ?? 0) > 60)
    }

    @Test("Without a chosen number the goal's own window still decides")
    func theGoalDecidesOtherwise() {
        let generalist = testUser(goal: .generalFitness)
        let first = week(1, [
            day(1, "Push", [lift("barbell_bench_press", sets: 3, reps: 5, kg: 60)]).finished()
        ])

        #expect(next(after: [first], user: generalist).only.sets[0].targetReps == 8)
    }

    @Test("A pyramid is left exactly as it was")
    func aPyramidIsLeftAlone() {
        var pyramid = lift("barbell_bench_press", sets: 3, reps: 12, kg: 40)
        pyramid.sets[1].targetReps = 10
        pyramid.sets[1].targetWeightKg = 45
        pyramid.sets[2].targetReps = 8
        pyramid.sets[2].targetWeightKg = 50

        let after = next(after: [week(1, [day(1, "Push", [pyramid]).finished()])])

        #expect(after.only.sets.map(\.targetReps) == [12, 10, 8])
        #expect(after.only.sets.map(\.targetWeightKg) == [40, 45, 50])
    }

    // The newest week is the client's latest word. An older session that was
    // performed must not be what the next week is built from.
    @Test("An edit never trained is not overruled by an older session")
    func anUntrainedEditStands() {
        let trained = week(1, [
            day(1, "Push", [lift("barbell_bench_press", sets: 3, reps: 8, kg: 60)]).finished()
        ])
        let edited = week(2, [
            day(1, "Push", [lift("barbell_bench_press", sets: 5, reps: 5, kg: 80, pinned: 5)])
        ])

        let after = next(after: [edited, trained])

        #expect(after.only.sets.count == 5)
        #expect(Set(after.only.sets.map(\.targetReps)) == [5])
        #expect(Set(after.only.sets.map(\.targetWeightKg)) == [80])
    }

    @Test("What today's adjustment added or cut does not join the plan")
    func todaysAdjustmentStaysInItsDay() {
        let cut = planned("barbell_bench_press", sets: 3, omitted: 2, weightKg: 60)
        var substitute = lift("push_up", sets: 3, reps: 12, kg: nil)
        substitute.addedBy = UUID()

        let after = next(after: [week(1, [day(1, "Push", [cut, substitute])])])

        #expect(after.workoutDays[0].exercises.map(\.exerciseKey) == ["barbell_bench_press"])
        #expect(after.only.sets.count == 3)
        #expect(after.only.sets.allSatisfy { $0.omittedBy == nil })
    }

    // A weight left blank in the editor is chosen at the bar. That choice is
    // the load, not the profile's estimate of one.
    @Test("A blank weight progresses from what was lifted")
    func aBlankWeightUsesWhatWasLifted() {
        var blank = lift("barbell_bench_press", sets: 3, reps: 8, kg: nil)
        blank.isCompleted = true
        blank.sets = blank.sets.map { set in
            var done = set
            done.actualReps = 8
            done.actualWeightKg = 50
            done.isCompleted = true
            return done
        }
        var trained = day(1, "Push", [blank])
        trained.status = .completed

        let after = next(after: [week(1, [trained])])

        #expect(after.only.sets[0].targetWeightKg == 50)
        #expect(after.only.sets[0].targetReps == 9)
    }

    @Test("A heavy day and a light day each keep their own line")
    func heavyAndLightStayApart() {
        let built = week(1, [
            day(1, "Heavy", [lift("barbell_bench_press", sets: 5, reps: 5, kg: 80, pinned: 5)]).finished(),
            day(4, "Light", [lift("barbell_bench_press", sets: 3, reps: 12, kg: 50, pinned: 12)]).finished()
        ])

        let after = next(after: [built])

        let heavy = after.workoutDays[0].exercises[0].sets[0]
        let light = after.workoutDays[1].exercises[0].sets[0]
        #expect(heavy.targetWeightKg == 80)
        #expect(heavy.targetReps == 6)
        #expect(light.targetWeightKg == 50)
        #expect(light.targetReps == 13)
    }

    @Test("The card describes the workout inside it")
    func theCardIsDescribed() {
        let after = next(after: [
            week(1, [
                day(1, "Push", [
                    lift("barbell_bench_press", sets: 3, reps: 8, kg: 60),
                    lift("push_up", sets: 3, reps: 12, kg: nil)
                ]).finished()
            ])
        ])

        let card = after.workoutDays[0]
        #expect(card.exerciseCount == 2)
        #expect(card.equipment == ["Barbell"])
        #expect(card.duration > 0)
    }

    // A key this build's catalog does not know is a row written by a later
    // one. It is still part of their workout.
    @Test("A movement the catalog does not know is carried rather than dropped")
    func anUnknownMovementIsCarried() {
        var unknown = lift("from_a_later_release", sets: 3, reps: 10, kg: 20)
        unknown.sets = unknown.sets.map { set in
            var done = set
            done.isCompleted = true
            return done
        }

        let after = next(after: [week(1, [day(1, "Push", [unknown])])])

        #expect(after.only.exerciseKey == "from_a_later_release")
        #expect(Set(after.only.sets.map(\.targetReps)) == [10])
    }

    @Test("The generator hands a week the client shaped to this, and a fresh cast to itself")
    func theGeneratorDefers() async {
        var kit = lifter
        kit.workoutDaysPerWeek = 3
        let built = week(1, [day(2, "Mine", [lift("barbell_bench_press", sets: 3, reps: 8, kg: 60)]).finished()])
        let generator = WeekPlanGenerator(catalog: testCatalog)
        let request = PlanRequest(
            user: kit, weekNumber: 2, startDate: Date(timeIntervalSince1970: Self.week), history: [built]
        )

        guard case .generated(let kept) = await generator.generate(request) else {
            Issue.record("no week")
            return
        }
        #expect(kept.origin == .custom)
        #expect(kept.workoutDays.map(\.title) == ["Mine"])

        var rewrite = request
        rewrite.freshCast = true
        rewrite.history = []
        guard case .generated(let written) = await generator.generate(rewrite) else {
            Issue.record("no week")
            return
        }
        #expect(written.origin == .generated)
        #expect(written.workoutDays.count == 3)
    }
}

private extension WeeklyPlan {
    var only: WorkoutExercise { workoutDays[0].exercises[0] }
}

private extension WorkoutDay {
    func finished() -> WorkoutDay {
        var done = self
        done.status = .completed
        done.exercises = exercises.map { exercise in
            var exercise = exercise
            exercise.isCompleted = true
            exercise.sets = exercise.sets.map { set in
                var set = set
                set.actualReps = set.targetReps
                set.actualWeightKg = set.targetWeightKg
                set.actualSeconds = set.targetSeconds
                set.isCompleted = true
                return set
            }
            return exercise
        }
        return done
    }
}
