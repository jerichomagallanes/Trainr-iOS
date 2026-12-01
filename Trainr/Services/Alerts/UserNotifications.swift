import Foundation
import UserNotifications

// The one thing the app ever puts on the lock screen: that the rest is over.
// With the app in front the system shows nothing, which is right: the screen
// says it there, and plays its own tone.
nonisolated struct UserNotifications: RestNotificationCenter {

    func mayNotify() async -> Bool {
        switch await status() {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined: return await ask()
        case .denied: return false
        @unknown default: return false
        }
    }

    func deliver(after interval: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = L10n.restOverTitle
        content.body = L10n.restOverBody
        content.sound = .default
        // The same identifier every time, so a rest given more time replaces
        // its own notification rather than leaving the earlier one to ring.
        let request = UNNotificationRequest(
            identifier: Self.identifier,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        )
        UNUserNotificationCenter.current().add(request)
    }

    func withdrawPending() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    }

    func withdrawDelivered() {
        UNUserNotificationCenter.current()
            .removeDeliveredNotifications(withIdentifiers: [Self.identifier])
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

    static let identifier = "rest-over"
}
