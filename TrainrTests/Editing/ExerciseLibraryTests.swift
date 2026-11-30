import Foundation
import Testing
@testable import Trainr

@Suite("The catalog as someone choosing a movement reads it")
struct ExerciseLibraryTests {

    private let library = ExerciseLibrary(catalog: testCatalog)

    @Test("Nothing typed and nothing chosen is the whole catalog, alphabetically")
    func everythingInOrder() {
        let all = library.matching()

        #expect(all.count == testCatalog.all.count)
        #expect(all.map { $0.name.lowercased() } == all.map { $0.name.lowercased() }.sorted())
    }

    @Test("Every word typed has to be in the name, in any order")
    func everyWordMatches() {
        let found = library.matching("press incline")

        #expect(!found.isEmpty)
        #expect(found.allSatisfy { $0.name.lowercased().contains("press") && $0.name.lowercased().contains("incline") })
        #expect(library.matching("  SQUAT  ").map(\.key).contains("barbell_squat"))
        #expect(library.matching("zzzz").isEmpty)
    }

    @Test("A name that starts with what was typed comes first")
    func prefixesLead() {
        let found = library.matching("plank")

        #expect(found.first?.key == "plank")
        #expect(found.map(\.key).contains("side_plank"))
    }

    @Test("The filters narrow by kit and by the prime mover")
    func filtersNarrow() {
        let found = library.matching(equipment: [.dumbbell, .barbell], muscles: [.chest])

        #expect(!found.isEmpty)
        #expect(found.allSatisfy { [.dumbbell, .barbell].contains($0.equipment) && $0.primary == .chest })
    }

    @Test("An alternative trains the same thing with what the client owns")
    func alternativesFit() throws {
        let bench = try #require(testCatalog["barbell_bench_press"])
        let found = library.alternatives(
            to: "barbell_bench_press", owned: [.dumbbell], injuries: [], taken: ["dumbbell_bench_press"]
        )

        #expect(!found.isEmpty)
        #expect(found.count <= 5)
        #expect(!found.map(\.key).contains("barbell_bench_press"))
        #expect(!found.map(\.key).contains("dumbbell_bench_press"))
        #expect(found.allSatisfy { $0.equipment == .dumbbell || $0.equipment == Equipment.none })
        #expect(found.allSatisfy { $0.primary == bench.primary || $0.pattern == bench.pattern })
        #expect(found.allSatisfy { $0.measure != .duration })
    }

    @Test("A movement an injury rules out is never suggested")
    func injuriesAreRespected() {
        let found = library.alternatives(
            to: "barbell_squat", owned: Set(Equipment.allCases), injuries: [.knee], taken: []
        )

        #expect(found.allSatisfy { !InjuryGuard.excludes($0, for: [.knee]) })
    }

    @Test("A hold is only ever swapped for another hold")
    func holdsStayHolds() {
        let found = library.alternatives(to: "plank", owned: Set(Equipment.allCases), injuries: [], taken: [])

        #expect(!found.isEmpty)
        #expect(found.allSatisfy { $0.measure == .duration })
        #expect(library.alternatives(to: "nope", owned: [], injuries: [], taken: []).isEmpty)
    }
}

@Suite("What a movement added by hand starts with")
struct ExercisePrefillTests {

    private let prefill = ExercisePrefill(catalog: testCatalog)
    private let lifter = testUser()

    @Test("A movement never trained arrives with numbers already in it")
    func aNewMovementIsFilled() throws {
        let bench = try #require(
            prefill.exercise(for: "barbell_bench_press", user: lifter, history: [], now: .now)
        )

        #expect(bench.name == "Bench Press (Barbell)")
        #expect(bench.sets.count == 3)
        #expect(bench.restTime != nil)
        #expect(bench.sets.allSatisfy { $0.targetReps == 6 && ($0.targetWeightKg ?? 0) >= 20 })
    }

    // The point of asking the engine rather than leaving the row empty.
    @Test("A movement trained before arrives one step on from where it was left")
    func aTrainedMovementMovesOn() throws {
        var done = testDay([planned("barbell_bench_press", sets: 3, performed: 3, weightKg: 60)])
        done.status = .completed
        let history = WeeklyPlan(
            userID: lifter.id, weekNumber: 1, title: "Week",
            startDate: Date(timeIntervalSince1970: 0), workoutDays: [done]
        )

        let bench = try #require(prefill.exercise(
            for: "barbell_bench_press", user: lifter, history: [history],
            now: Date(timeIntervalSince1970: 7 * 86_400)
        ))

        #expect(bench.sets[0].targetWeightKg == 60)
        #expect(bench.sets[0].targetReps == 9)
    }

    @Test("A replacement keeps the shape it was given")
    func theShapeIsKept() throws {
        let squat = try #require(prefill.exercise(
            for: "barbell_squat", user: lifter, history: [], now: .now, sets: 5, restSeconds: 200
        ))

        #expect(squat.sets.map(\.setNumber) == [1, 2, 3, 4, 5])
        #expect(squat.restTime == 200)
    }

    @Test("A run is one block and a hold is three sets")
    func timedShapes() throws {
        let run = try #require(prefill.exercise(for: "running", user: lifter, history: [], now: .now))
        let plank = try #require(prefill.exercise(for: "plank", user: lifter, history: [], now: .now))

        #expect(run.sets.count == 1)
        #expect((run.sets[0].targetSeconds ?? 0) > 0)
        #expect(plank.sets.count == 3)
        #expect(prefill.exercise(for: "nope", user: lifter, history: [], now: .now) == nil)
    }
}

@Suite("The best a client has done at one movement")
struct ExerciseRecordsTests {

    private func session(_ week: Int, _ sets: [PerformedSet]) -> ExerciseSession {
        ExerciseSession(
            dayID: UUID(), title: "Push", weekNumber: week, dayNumber: 1, weekStart: nil,
            weekCreatedAt: .distantPast, measure: .weightAndReps, sets: sets
        )
    }

    private func set(_ number: Int, reps: Int? = nil, kg: Double? = nil, seconds: Int? = nil) -> PerformedSet {
        PerformedSet(setNumber: number, reps: reps, weightKg: kg, seconds: seconds)
    }

    // Newest first, the order the store hands them over in.
    private var bench: [ExerciseSession] {
        [
            session(3, [set(1, reps: 5, kg: 80), set(2, reps: 4, kg: 80)]),
            session(2, [set(1, reps: 10, kg: 60), set(2, reps: 12, kg: 60)]),
            session(1, [set(1, reps: 8, kg: 50)])
        ]
    }

    @Test("The records are read off what was logged")
    func recordsAreRead() {
        let records = ExerciseRecords(bench)

        #expect(records.heaviest == set(1, reps: 5, kg: 80))
        #expect(records.strongest == set(1, reps: 5, kg: 80))
        #expect(abs((records.estimatedOneRepMaxKg ?? 0) - 80 * (1 + 5 / 30.0)) < 0.01)
        #expect(records.biggest == set(2, reps: 12, kg: 60))
    }

    // Twenty reps says more about endurance than about a maximum.
    @Test("The estimate stops counting reps at twelve")
    func theEstimateIsClamped() {
        #expect(set(1, reps: 20, kg: 60).oneRepMaxKg == set(1, reps: 12, kg: 60).oneRepMaxKg)
        #expect(set(1, reps: 1, kg: 100).oneRepMaxKg == 100)
    }

    @Test("A bodyweight movement has reps and a timed one has seconds")
    func unloadedRecords() {
        let pushUps = ExerciseRecords([session(1, [set(1, reps: 12), set(2, reps: 15)])])
        #expect(pushUps.heaviest == nil)
        #expect(pushUps.mostReps == 15)

        let planks = ExerciseRecords([session(1, [set(1, seconds: 45), set(2, seconds: 60)])])
        #expect(planks.longestSeconds == 60)
        #expect(ExerciseRecords([]).isEmpty)
    }

    @Test("The chart reads oldest first with one point a session")
    func theChartIsOrdered() {
        #expect(bench.bestPerSession.map(\.best) == [50, 60, 80])
    }
}

@Suite("A name for a workout nobody named")
struct WorkoutFocusTests {

    @Test("A workout is named for the two things it trains most, ties in the client's order")
    func theFocusIsCounted() {
        let push = [
            planned("barbell_bench_press", sets: 4), planned("push_up", sets: 3),
            planned("plank", sets: 1), planned("barbell_squat", sets: 2)
        ]
        #expect(WorkoutFocus.of(push, catalog: testCatalog) == [.chest, .legs])

        let even = [planned("barbell_squat", sets: 3), planned("barbell_bench_press", sets: 3)]
        #expect(WorkoutFocus.of(even, catalog: testCatalog) == [.legs, .chest])
        #expect(WorkoutFocus.of([planned("running", sets: 1)], catalog: testCatalog) == [.cardio])
        #expect(WorkoutFocus.of([], catalog: testCatalog).isEmpty)
    }
}
