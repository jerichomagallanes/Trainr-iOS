import Foundation

// The pause between two sets, counted down from the tick that ended the first.
// It knows when it ends rather than counting ticks, as the exercise countdown
// does, so a spell in the background loses no time.
nonisolated struct RestTimerUi: Equatable, Sendable {
    // The set whose tick started it: un-ticking that set is taking the rest back.
    var exerciseID: UUID?
    var setNumber: Int
    var totalSeconds: Int
    var remainingSeconds: Int
    var endsAt: Date

    static func started(
        exerciseID: UUID?, setNumber: Int, seconds: Int, from now: Date
    ) -> RestTimerUi {
        RestTimerUi(
            exerciseID: exerciseID, setNumber: setNumber, totalSeconds: seconds,
            remainingSeconds: seconds, endsAt: now.addingTimeInterval(TimeInterval(seconds))
        )
    }

    var display: String {
        let seconds = remainingSeconds % 60
        return "\(remainingSeconds / 60):" + (seconds < 10 ? "0" : "") + "\(seconds)"
    }

    var fractionLeft: Double {
        totalSeconds <= 0 ? 0 : min(max(Double(remainingSeconds) / Double(totalSeconds), 0), 1)
    }

    // Whole seconds, rounded up: zero only once the rest has truly ended.
    func remaining(at now: Date) -> Int {
        max(Int(endsAt.timeIntervalSince(now).rounded(.up)), 0)
    }

    // False once there is nothing left to count.
    mutating func advance(to now: Date) -> Bool {
        remainingSeconds = remaining(at: now)
        return remainingSeconds > 0
    }

    mutating func extend(by seconds: Int, at now: Date) {
        totalSeconds += seconds
        endsAt = endsAt.addingTimeInterval(TimeInterval(seconds))
        remainingSeconds = remaining(at: now)
    }
}
