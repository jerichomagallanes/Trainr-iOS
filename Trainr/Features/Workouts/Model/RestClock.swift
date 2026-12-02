import Foundation

// The countdown behind the rest between sets: it holds the rest, counts it
// down once a second, and says when it has run out. When a rest starts is not
// its business; the screen's model decides that.
final class RestClock {

    private(set) var rest: RestTimerUi?
    var onChange: (RestTimerUi?) -> Void = { _ in }
    var onFinished: () -> Void = {}

    private var ticker: Task<Void, Never>?
    // What says the rest is over where this clock cannot: on the lock screen.
    private let alerts: any TimerAlerts

    init(alerts: any TimerAlerts = SilentTimerAlerts()) {
        self.alerts = alerts
    }

    func start(_ rest: RestTimerUi) {
        stopTicking()
        set(rest)
        alerts.schedule(.rest, endingAt: rest.endsAt)
        startTicking()
    }

    // The alert goes with the rest it was set for. With no rest running there
    // is nothing to call off.
    func cancel() {
        stopTicking()
        guard rest != nil else { return }
        set(nil)
        alerts.cancel(.rest)
    }

    // Un-ticking the set that started a rest takes the rest back with it.
    func takeBack(exerciseID: UUID?, setNumber: Int) {
        guard let rest, rest.exerciseID == exerciseID, rest.setNumber == setNumber else { return }
        cancel()
    }

    func extend(by seconds: Int, at now: Date = Date()) {
        guard var extended = rest else { return }
        extended.extend(by: seconds, at: now)
        set(extended)
        alerts.schedule(.rest, endingAt: extended.endsAt)
    }

    // Taking off more than is left is skipping it: the rest ends here, and
    // says nothing, as a skip says nothing.
    func shorten(by seconds: Int, at now: Date = Date()) {
        guard var shortened = rest else { return }
        shortened.extend(by: -seconds, at: now)
        guard shortened.remainingSeconds > 0 else { return cancel() }
        set(shortened)
        alerts.schedule(.rest, endingAt: shortened.endsAt)
    }

    // The screen went away. The rest keeps its end time, so nothing is lost by
    // not counting while nobody is looking. Its alert goes with the screen: a
    // rest with no bar to come back to has nothing to announce.
    func pause() {
        stopTicking()
        if rest != nil { alerts.cancel(.rest) }
    }

    // The app left the front. Counting stops, but the alert stays: saying the
    // end from the lock screen is what it is for.
    func suspend() { stopTicking() }

    // And came back: a rest that ran out in between is simply over, and one
    // still running is handed to the lock screen again.
    func resume(at now: Date = Date()) {
        guard rest != nil, ticker == nil, tick(at: now), let rest else { return }
        alerts.schedule(.rest, endingAt: rest.endsAt)
        startTicking()
    }

    // Running out ends the rest and says so. It ticks nothing and writes
    // nothing: the next set is still the client's to do and to log.
    @discardableResult
    func tick(at now: Date) -> Bool {
        guard var counted = rest else { return false }
        if counted.advance(to: now) {
            set(counted)
            return true
        }
        // Nothing is called off here: the alert for this rest is ringing, or
        // about to.
        set(nil)
        onFinished()
        return false
    }

    private func set(_ rest: RestTimerUi?) {
        self.rest = rest
        onChange(rest)
    }

    // Weak on purpose: there is no deinit to cancel from.
    private func startTicking() {
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                guard let self, self.tick(at: Date()) else { return }
            }
        }
    }

    private func stopTicking() {
        ticker?.cancel()
        ticker = nil
    }
}
