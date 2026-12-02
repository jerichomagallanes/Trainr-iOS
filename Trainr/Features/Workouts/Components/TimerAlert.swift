import AudioToolbox
import UIKit

// A rest that ends while the phone is in a pocket has to be felt as well as
// heard, and the tone is the alarm the system already plays for a finished
// timer, so a silenced phone stays silent.
enum TimerAlert {

    private static let alarm: SystemSoundID = 1005

    // Said in words too: a panel that has gone from the bottom of the screen
    // says nothing by itself.
    static func restOver() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        AudioServicesPlaySystemSound(alarm)
        UIAccessibility.post(notification: .announcement, argument: L10n.restOver)
    }
}
