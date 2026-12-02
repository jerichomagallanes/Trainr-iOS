import SwiftUI

// What the session has come to so far, pinned under the top bar so it reads the
// same whichever movement is on screen: how long it has taken, how much was
// lifted, how many sets are done. Nothing starts the time: it counts from the
// first set ticked and stands still once the day is finished. The line under
// the figures is how much of the day is done.
struct WorkoutStatsStrip: View {
    let session: SessionClockUi?
    let volumeKg: Double
    let ticked: Int
    let planned: Int
    var units = UnitSystem.metric

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: Spacing.tight) {
                duration
                stat(L10n.statVolume, value: volume)
                stat(L10n.statSets, value: "\(ticked)")
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
            progress
        }
        .background(Color.surfacePage)
    }

    @ViewBuilder
    private var duration: some View {
        if let session, session.isRunning {
            TimelineView(.periodic(from: session.startedAt, by: 1)) { moment in
                durationStat(seconds: session.seconds(at: moment.date))
            }
        } else {
            durationStat(seconds: session.flatMap { $0.seconds(at: $0.endedAt ?? $0.startedAt) })
        }
    }

    private func durationStat(seconds: Int?) -> some View {
        let time = SessionClockUi.display(seconds ?? 0)
        let isRunning = session?.isRunning == true
        return stat(
            L10n.statDuration, value: time,
            ink: isRunning ? .brandStrong : (session == nil ? .onSurfaceMuted : .onSurface),
            spoken: session == nil ? nil
                : (isRunning ? L10n.sessionTimeDescription(time) : L10n.sessionTookDescription(time))
        )
    }

    private var volume: String {
        let shown = Int(WeightUnit.forDisplay(volumeKg, in: units).rounded())
        let grouped = shown.formatted(.number.grouping(.automatic))
        return units == .imperial ? L10n.volumeLbFormat(grouped) : L10n.volumeKgFormat(grouped)
    }

    private func stat(
        _ label: String, value: String, ink: Color = .onSurface, spoken: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: Spacing.extraSmall) {
            Text(label)
                .font(.labelSmall)
                .foregroundStyle(Color.onSurfaceMuted)
            Text(value)
                .font(.oneOff(20, .semibold))
                // Figures of one width, so the time does not shuffle as it counts.
                .monospacedDigit()
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // One thing to read per figure, and the time not read out every second.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken ?? "\(label), \(value)")
    }

    private var progress: some View {
        GeometryReader { track in
            Rectangle()
                .fill(Color.brand)
                .frame(width: track.size.width * fraction)
        }
        .frame(height: 3)
        .background(Color.trackEmpty)
        .accessibilityHidden(true)
    }

    private var fraction: CGFloat {
        planned <= 0 ? 0 : min(max(CGFloat(ticked) / CGFloat(planned), 0), 1)
    }
}

#Preview {
    VStack(spacing: Spacing.medium) {
        WorkoutStatsStrip(session: nil, volumeKg: 0, ticked: 0, planned: 17)
        WorkoutStatsStrip(
            session: SessionClockUi(startedAt: Date().addingTimeInterval(-252)),
            volumeKg: 1440, ticked: 4, planned: 17
        )
    }
}
