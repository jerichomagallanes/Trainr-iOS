import Foundation

// The two countdowns a workout has, and so the two ends there are to say: the
// rest between sets, and a set that is itself a span of time.
nonisolated enum Countdown: Sendable, CaseIterable {
    case rest
    case hold
}

// What says a countdown is over when the screen cannot: the phone is locked,
// or another app is in front. It is told when each ends, never asked to count.
// The two are kept apart, because a rest can be running while a hold is.
nonisolated protocol TimerAlerts: Sendable {

    // A countdown has one end, so a later call replaces an earlier one.
    func schedule(_ countdown: Countdown, endingAt end: Date)

    // The countdown was skipped, paused, taken back or left behind: nothing is
    // to be said, and anything already said is taken down.
    func cancel(_ countdown: Countdown)

    // The app is in front again, so whatever the lock screen said has been seen.
    func seen()
}

// For previews, tests, and a launch that is itself a test: nothing reaches the
// system, and nobody is asked for leave to notify.
nonisolated struct SilentTimerAlerts: TimerAlerts {
    func schedule(_ countdown: Countdown, endingAt end: Date) {}
    func cancel(_ countdown: Countdown) {}
    func seen() {}
}

// The notification centre, as much of it as a countdown needs.
nonisolated protocol TimerNotificationCenter: Sendable {

    // Asks the first time, and answers from then on.
    func mayNotify() async -> Bool
    func deliver(_ countdown: Countdown, after interval: TimeInterval)
    func withdrawPending(_ countdown: Countdown)
    func withdrawDelivered(_ countdowns: [Countdown])
}

nonisolated enum TimerAlertWish: Sendable {
    case schedule(Countdown, Date)
    case cancel(Countdown)
    case seen
}

// One wish at a time, in the order they were made. Leave to notify is asked
// the first time a countdown runs, and the answer can take as long as the
// person takes to read the question: a rest skipped meanwhile must still end
// up with nothing scheduled, so nothing may overtake anything.
actor TimerAlertPlanner {

    private let center: any TimerNotificationCenter
    private let now: @Sendable () -> Date

    init(center: any TimerNotificationCenter, now: @escaping @Sendable () -> Date = { Date() }) {
        self.center = center
        self.now = now
    }

    func grant(_ wish: TimerAlertWish) async {
        switch wish {
        case .schedule(let countdown, let end):
            await schedule(countdown, endingAt: end)
        case .cancel(let countdown):
            center.withdrawPending(countdown)
            center.withdrawDelivered([countdown])
        case .seen:
            center.withdrawDelivered(Countdown.allCases)
        }
    }

    private func schedule(_ countdown: Countdown, endingAt end: Date) async {
        guard await center.mayNotify() else { return }
        let interval = end.timeIntervalSince(now())
        // The countdown ran out while the question was being answered. The app
        // was in front for that, so there is nothing left to say.
        guard interval >= Self.shortest else {
            center.withdrawPending(countdown)
            return
        }
        center.deliver(countdown, after: interval)
    }

    private static let shortest: TimeInterval = 1
}

// The end of a countdown, handed to the system to keep: the app stops counting
// when it is suspended, and the system does not.
nonisolated final class SystemTimerAlerts: TimerAlerts {

    private let wishes: AsyncStream<TimerAlertWish>.Continuation

    init(center: any TimerNotificationCenter = UserNotifications()) {
        let planner = TimerAlertPlanner(center: center)
        let (stream, continuation) = AsyncStream.makeStream(of: TimerAlertWish.self)
        wishes = continuation
        Task {
            for await wish in stream {
                await planner.grant(wish)
            }
        }
    }

    func schedule(_ countdown: Countdown, endingAt end: Date) { wishes.yield(.schedule(countdown, end)) }

    func cancel(_ countdown: Countdown) { wishes.yield(.cancel(countdown)) }

    func seen() { wishes.yield(.seen) }
}
