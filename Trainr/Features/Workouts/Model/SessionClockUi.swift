import Foundation

// How long today's session has taken: counted from the first thing done, on
// the wall clock so it carries on through leaving the screen or the app, and
// standing still once the day is finished.
nonisolated struct SessionClockUi: Equatable, Sendable {
    var startedAt: Date
    // Nil while the session is still going.
    var endedAt: Date?

    var isRunning: Bool { endedAt == nil }

    // Nil when there is nothing honest to show: a clock set back behind the
    // start, or a session left so long that it is no longer one being trained.
    func seconds(at now: Date) -> Int? {
        let span = (endedAt ?? now).timeIntervalSince(startedAt)
        guard span >= 0, span < Self.staleAfter else { return nil }
        return Int(span)
    }

    // What a finished session took, in whole minutes and never fewer than
    // one. Nil while it is still going, and whenever seconds(at:) is.
    var tookMinutes: Int? {
        guard let endedAt, let seconds = seconds(at: endedAt) else { return nil }
        return max((seconds + 59) / 60, 1)
    }

    // The clock of a day, when it has one: a day begun.
    static func of(_ day: WorkoutDay) -> SessionClockUi? {
        day.startedAt.map { SessionClockUi(startedAt: $0, endedAt: day.completedAt) }
    }

    // Minutes and seconds, and hours only once there is one.
    static func display(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = seconds % 3600 / 60
        let rest = seconds % 60
        let padded = (rest < 10 ? "0" : "") + "\(rest)"
        guard hours > 0 else { return "\(minutes):\(padded)" }
        return "\(hours):" + (minutes < 10 ? "0" : "") + "\(minutes):\(padded)"
    }

    static let staleAfter: TimeInterval = 4 * 60 * 60
}
