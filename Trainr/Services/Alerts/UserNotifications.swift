import Foundation
import UserNotifications

// The only things the app ever puts on the lock screen: that a rest is over,
// and that a timed set is. With the app in front the system shows nothing,
// which is right: the screen says it there, and plays its own tone.
nonisolated struct UserNotifications: TimerNotificationCenter {

    func mayNotify() async -> Bool {
        switch await status() {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined: return await ask()
        case .denied: return false
        @unknown default: return false
        }
    }

    func deliver(_ countdown: Countdown, after interval: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = Self.title(of: countdown)
        content.body = Self.body(of: countdown)
        content.sound = .default
        // The same identifier every time, so a countdown given more time
        // replaces its own notification rather than leaving the earlier one
        // to ring.
        let request = UNNotificationRequest(
            identifier: Self.identifier(of: countdown),
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        )
        UNUserNotificationCenter.current().add(request)
    }

    func withdrawPending(_ countdown: Countdown) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [Self.identifier(of: countdown)])
    }

    func withdrawDelivered(_ countdowns: [Countdown]) {
        UNUserNotificationCenter.current()
            .removeDeliveredNotifications(withIdentifiers: countdowns.map(Self.identifier(of:)))
    }

    private func status() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    // A refusal and an error are the same answer here: nothing is said.
    private func ask() async -> Bool {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    continuation.resume(returning: granted)
                }
        }
    }

    static func identifier(of countdown: Countdown) -> String {
        switch countdown {
        case .rest: "rest-over"
        case .hold: "hold-over"
        }
    }

    private static func title(of countdown: Countdown) -> String {
        switch countdown {
        case .rest: L10n.restOverTitle
        case .hold: L10n.holdOverTitle
        }
    }

    private static func body(of countdown: Countdown) -> String {
        switch countdown {
        case .rest: L10n.restOverBody
        case .hold: L10n.holdOverBody
        }
    }
}
