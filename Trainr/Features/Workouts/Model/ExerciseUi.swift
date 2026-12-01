import Foundation

nonisolated struct ExerciseUi: Identifiable, Equatable, Sendable {
    var position: Int
    var exerciseID: UUID?
    var name: String
    var description: String
    var minutes: Int
    var measure = ExerciseMeasure.reps
    var sets: [ExerciseSet] = []
    // Today's adjustment hides these rows but storage still holds them, so
    // their numbers are taken and a new set may not reuse one.
    var omittedSetNumbers: [Int] = []
    var previousSets: [ExerciseSet] = []
    var videoURL: String?
    // What the movement trains and how to perform it, both owned by the
    // catalog rather than stored with the week.
    var primaryMuscle = ""
    var secondaryMuscles: [String] = []
    var steps: [String] = []
    // Every injury the client declared that this movement asks care with.
    var cautions: [Injury] = []
    var isCompleted = false
    // How long the countdown between this movement's sets runs. Zero is none.
    var restSeconds = 0
    // Movements that share a group are a superset; the letter is what the card
    // calls it, and is nil once the rest of the superset is not in today's
    // session.
    var supersetGroup: Int?
    var supersetLetter: Int?

    var id: Int { position }

    // A weight never lifted before is the app's guess from the profile, and
    // the card says so.
    var isEstimated: Bool {
        measure == .weightAndReps && previousSets.isEmpty && sets.contains { $0.targetWeightKg != nil }
    }

    // The set a countdown times: the next span of time still to be held, when
    // it says how long. A movement counted in reps has none, and the time
    // between its sets is the rest's to count.
    var measuredSet: ExerciseSet? {
        guard measure == .duration, let next = sets.first(where: \.isStillToHold),
              (next.targetSeconds ?? 0) > 0
        else { return nil }
        return next
    }
}

nonisolated extension ExerciseSet {
    // Neither held nor ticked, and still in today's session.
    var isStillToHold: Bool { actualSeconds == nil && !isCompleted && omittedBy == nil }
}

// A countdown that knows when it ends rather than counting ticks: a late tick,
// or a spell in the background, otherwise loses time for good.
nonisolated struct ExerciseTimerUi: Equatable, Sendable {
    var position: Int
    // The row the countdown was started on: a reload may leave a different
    // movement at that position, and the hold must not follow it there.
    var exerciseID: UUID?
    // The set being held. What the countdown measured is that set's and no
    // other's, whichever set is next by the time it runs out.
    var setNumber: Int
    var remainingSeconds: Int
    var isRunning: Bool
    var totalSeconds: Int
    // Nil while paused, when remainingSeconds is the truth instead.
    var endsAt: Date?
    // Ran out rather than was stopped: it stays on the row at 0:00 saying so,
    // and offers no way to carry on, because there is nothing left to count.
    var isFinished = false

    init(
        position: Int, exerciseID: UUID? = nil, setNumber: Int = 0, remainingSeconds: Int,
        isRunning: Bool, totalSeconds: Int? = nil, endsAt: Date? = nil, isFinished: Bool = false
    ) {
        self.position = position
        self.exerciseID = exerciseID
        self.setNumber = setNumber
        self.remainingSeconds = remainingSeconds
        self.isRunning = isRunning
        self.totalSeconds = totalSeconds ?? remainingSeconds
        self.endsAt = endsAt
        self.isFinished = isFinished
    }

    static func running(
        position: Int, exerciseID: UUID? = nil, setNumber: Int = 0, totalSeconds: Int,
        from now: Date
    ) -> ExerciseTimerUi {
        ExerciseTimerUi(
            position: position, exerciseID: exerciseID, setNumber: setNumber,
            remainingSeconds: totalSeconds, isRunning: true, totalSeconds: totalSeconds,
            endsAt: now.addingTimeInterval(TimeInterval(totalSeconds))
        )
    }

    // Whole seconds, rounded up: zero only once the interval has truly ended.
    func remaining(at now: Date) -> Int {
        guard let endsAt else { return remainingSeconds }
        return max(Int(endsAt.timeIntervalSince(now).rounded(.up)), 0)
    }

    mutating func advance(to now: Date) -> Bool {
        remainingSeconds = remaining(at: now)
        return remainingSeconds > 0
    }

    mutating func pause(at now: Date) {
        remainingSeconds = remaining(at: now)
        endsAt = nil
        isRunning = false
    }

    mutating func resume(at now: Date) {
        endsAt = now.addingTimeInterval(TimeInterval(remainingSeconds))
        isRunning = true
    }

    mutating func finish() {
        remainingSeconds = 0
        endsAt = nil
        isRunning = false
        isFinished = true
    }

    mutating func reset() {
        remainingSeconds = totalSeconds
        endsAt = nil
        isRunning = false
        isFinished = false
    }

    var display: String { SetFormatting.seconds(remainingSeconds) }
}
