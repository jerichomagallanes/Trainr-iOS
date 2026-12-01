import Foundation

// The week after one the client shaped by hand. Its workouts, its movements,
// their order and how many sets each has are the client's and come back
// exactly; the engine is asked only what the numbers should be, one movement
// at a time. No skeleton is built and no limit is checked: those describe a
// week the app would write, and this is not one.
nonisolated struct CustomWeekProgression: Sendable {

    private let catalog: any ExerciseCatalog

    init(catalog: any ExerciseCatalog) {
        self.catalog = catalog
    }

    func next(after previous: WeeklyPlan, request: PlanRequest) -> WeeklyPlan {
        WeeklyPlan(
            userID: request.user.id,
            weekNumber: request.weekNumber,
            title: previous.title.withoutWeekNumber,
            startDate: request.startDate,
            workoutDays: previous.workoutDays.sorted { $0.dayNumber < $1.dayNumber }.map { day in
                var next = day.unlogged()
                next.exercises = day.exercises.filter { $0.addedBy == nil }.map {
                    progressed($0, on: day, of: previous, request: request)
                }
                return next.described(for: request.user, catalog: catalog)
            },
            origin: .custom
        )
    }

    private func progressed(
        _ exercise: WorkoutExercise,
        on day: WorkoutDay,
        of previous: WeeklyPlan,
        request: PlanRequest
    ) -> WorkoutExercise {
        var carried = exercise.unlogged()
        // Logged in another measure than the catalog gives it today, the
        // engine would be answering about a different exercise.
        guard let movement = catalog[exercise.exerciseKey], movement.measure == exercise.measure else {
            return carried
        }
        // A pyramid is a decision about each set, and one number for all of
        // them would undo it.
        guard exercise.asksTheSameOfEverySet else { return carried }
        let line = line(of: exercise, on: day, of: previous, request: request)
        // Nothing performed means nothing to judge, and the targets are the
        // client's latest word on what they want to try: reaching past them
        // for an older session would quietly discard an edit they made and
        // never got to train.
        guard line.first?.wasTrained(exercise.exerciseKey) == true else { return carried }

        let target = ProgressionEngine.next(ProgressionRequest(
            user: request.user,
            exercise: movement,
            history: ExerciseHistory.from(
                line.map(\.anchoredOnWhatWasLifted), exerciseKey: exercise.exerciseKey
            ),
            sets: exercise.sets.count,
            now: request.startDate.addingTimeInterval(Double(day.dayNumber - 1) * Self.secondsPerDay),
            cautioned: !InjuryGuard.cautions(for: movement, injuries: request.user.injuries).isEmpty,
            repWindow: exercise.pinnedReps.map { window(from: $0, request: request, movement: movement) }
        ))
        guard let last = target.sets.last else { return carried }
        // The engine answers with fewer sets after a month away. How many sets
        // a movement has here is the client's, so the count stands and only
        // what each set asks for is taken from the answer.
        carried.sets = carried.sets.enumerated().map { index, set in
            let asked = target.sets.indices.contains(index) ? target.sets[index] : last
            var next = set
            next.targetReps = asked.targetReps
            next.targetWeightKg = asked.targetWeightKg
            next.targetSeconds = asked.targetSeconds
            return next
        }
        return carried
    }

    // The client's number is where the window opens, and it is as wide as the
    // goal's own, so the climb before the load moves is the one they would
    // have had on a written week.
    private func window(
        from pinned: Int, request: PlanRequest, movement: CatalogExercise
    ) -> ClosedRange<Int> {
        let goal = RepWindow.forExercise(request.user, movement)
        return pinned...(pinned + (goal.upperBound - goal.lowerBound))
    }

    // The weeks this movement is read from, the one just trained first. A
    // movement trained twice a week the same way has one history, and each
    // session is a rung on it. Trained twice a week differently, a heavy day
    // and a light one, each day is its own line: read together, the light
    // day's numbers would be what the heavy day progressed from.
    private func line(
        of exercise: WorkoutExercise,
        on day: WorkoutDay,
        of previous: WeeklyPlan,
        request: PlanRequest
    ) -> [WeeklyPlan] {
        let weeks = [previous] + request.history.filter { $0.weekNumber != previous.weekNumber }
        let asked = previous.workoutDays
            .compactMap { other in
                other.exercises.first { $0.addedBy == nil && $0.exerciseKey == exercise.exerciseKey }
            }
            .map { $0.sets.first.map(Asked.init) }
        guard Set(asked).count > 1 else { return weeks }
        return weeks.map { week in
            var only = week
            only.workoutDays = week.workoutDays.filter { $0.dayNumber == day.dayNumber }
            return only
        }
    }

    private static let secondsPerDay = 86_400.0
}

// What one set asks for, as a value two sets can be compared by.
private nonisolated struct Asked: Hashable {
    var reps: Int?
    var weightKg: Double?
    var seconds: Int?

    init(_ set: ExerciseSet) {
        reps = set.targetReps
        weightKg = set.targetWeightKg
        seconds = set.targetSeconds
    }
}

private nonisolated extension WorkoutExercise {
    var asksTheSameOfEverySet: Bool {
        !sets.isEmpty && Set(sets.map(Asked.init)).count == 1
    }
}

private nonisolated extension WeeklyPlan {

    func wasTrained(_ exerciseKey: String) -> Bool {
        workoutDays.contains { day in
            day.exercises.contains {
                $0.addedBy == nil && $0.exerciseKey == exerciseKey && $0.sets.contains(where: \.isCompleted)
            }
        }
    }

    // A weight left blank in the editor is filled in at the bar. What was
    // lifted is then the only load there is to progress from, and reading the
    // blank as no load at all would send the movement back to an estimate.
    var anchoredOnWhatWasLifted: WeeklyPlan {
        var anchored = self
        anchored.workoutDays = workoutDays.map { day in
            var day = day
            day.exercises = day.exercises.map { exercise in
                guard exercise.measure == .weightAndReps else { return exercise }
                var exercise = exercise
                exercise.sets = exercise.sets.map { set in
                    var set = set
                    set.targetWeightKg = set.targetWeightKg ?? set.actualWeightKg
                    return set
                }
                return exercise
            }
            return day
        }
        return anchored
    }
}
