import SwiftUI

// How long the session has been going, in the bar at the top so it is in the
// same place whichever movement is on screen. Nothing starts or stops it: it
// counts from the first thing done and stands still once the day is finished.
// The dot is there only while it is counting.
struct SessionClock: View {

    let session: SessionClockUi

    var body: some View {
        if let endedAt = session.endedAt {
            face(at: endedAt)
        } else {
            TimelineView(.periodic(from: session.startedAt, by: 1)) { moment in
                face(at: moment.date)
            }
        }
    }

    @ViewBuilder
    private func face(at date: Date) -> some View {
        if let seconds = session.seconds(at: date) {
            let time = SessionClockUi.display(seconds)
            HStack(spacing: Spacing.extraSmall) {
                if session.isRunning {
                    Circle().fill(Color.brand).frame(width: 8, height: 8)
                }
                Text(time)
                    .font(.labelLarge)
                    // Figures of one width, so the time does not shuffle as it counts.
                    .monospacedDigit()
                    .foregroundStyle(session.isRunning ? Color.onSurface : Color.onSurfaceMuted)
            }
            .padding(.trailing, Spacing.tight)
            // One thing to read, and not read out again every second.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                session.isRunning ? L10n.sessionTimeDescription(time) : L10n.sessionTookDescription(time)
            )
        }
    }
}

#Preview {
    VStack(spacing: Spacing.medium) {
        SessionClock(session: SessionClockUi(startedAt: Date().addingTimeInterval(-754)))
        SessionClock(
            session: SessionClockUi(
                startedAt: Date(timeIntervalSince1970: 0), endedAt: Date(timeIntervalSince1970: 2467)
            )
        )
    }
    .padding(Spacing.medium)
}
