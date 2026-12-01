import Foundation

// What says a rest is over when the screen cannot: the phone is locked, or
// another app is in front. It is told when the rest ends, never asked to count.
nonisolated protocol RestAlerts: Sendable {

    // A rest has one end, so a later call replaces an earlier one.
    func schedule(endingAt end: Date)

    // The rest was skipped, taken back or left behind: nothing is to be said,
    // and anything already said is taken down.
    func cancel()

    // The app is in front again, so whatever the lock screen said has been seen.
    func seen()
}

// For previews, tests, and a launch that is itself a test: nothing reaches the
// system, and nobody is asked for leave to notify.
nonisolated struct SilentRestAlerts: RestAlerts {
    func schedule(endingAt end: Date) {}
    func cancel() {}
    func seen() {}
}

// The notification centre, as much of it as a rest needs.
nonisolated protocol RestNotificationCenter: Sendable {

    // Asks the first time, and answers from then on.
    func mayNotify() async -> Bool
    func deliver(after interval: TimeInterval)
    func withdrawPending()
    func withdrawDelivered()
}

nonisolated enum RestAlertWish: Sendable {
    case schedule(Date)
    case cancel
    case seen
}

// One wish at a time, in the order they were made. Leave to notify is asked
// the first time a rest runs, and the answer can take as long as the person
// takes to read the question: a rest skipped meanwhile must still end up with
// nothing scheduled, so nothing may overtake anything.
actor RestAlertPlanner {

    private let center: any RestNotificationCenter
    private let now: @Sendable () -> Date

    init(center: any RestNotificationCenter, now: @escaping @Sendable () -> Date = { Date() }) {
        self.center = center
        self.now = now
    }

    func grant(_ wish: RestAlertWish) async {
        switch wish {
        case .schedule(let end):
            await schedule(endingAt: end)
        case .cancel:
            center.withdrawPending()
            center.withdrawDelivered()
        case .seen:
            center.withdrawDelivered()
        }
    }

    private func schedule(endingAt end: Date) async {
        guard await center.mayNotify() else { return }
        let interval = end.timeIntervalSince(now())
        // The rest ran out while the question was being answered. The app was
        // in front for that, so there is nothing left to say.
        guard interval >= Self.shortest else {
            center.withdrawPending()
            return
        }
        center.deliver(after: interval)
    }

    private static let shortest: TimeInterval = 1
}

// The end of a rest, handed to the system to keep: the app stops counting when
// it is suspended, and the system does not.
nonisolated final class SystemRestAlerts: RestAlerts {

    private let wishes: AsyncStream<RestAlertWish>.Continuation

    init(center: any RestNotificationCenter = UserNotifications()) {
        let planner = RestAlertPlanner(center: center)
        let (stream, continuation) = AsyncStream.makeStream(of: RestAlertWish.self)
        wishes = continuation
        Task {
            for await wish in stream {
                await planner.grant(wish)
            }
        }
    }

    func schedule(endingAt end: Date) { wishes.yield(.schedule(end)) }

    func cancel() { wishes.yield(.cancel) }

    func seen() { wishes.yield(.seen) }
}
