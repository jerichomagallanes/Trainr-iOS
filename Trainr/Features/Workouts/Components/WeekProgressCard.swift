import SwiftUI

struct WeekProgressCard: View {
    let week: WeekProgressUi

    // The title is one AttributedString in two weights, so its sizes are read
    // here rather than set by a modifier.
    @ScaledMetric(relativeTo: .body) private var numberSize = TextRole.body16.size
    @ScaledMetric(relativeTo: .subheadline) private var rangeSize = TextRole.body14.size
    let dateRange: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 0) {
                Color.surfaceEmphasis.frame(width: 12)

                VStack(spacing: Spacing.screen) {
                    heading
                    footing
                }
                .padding(Spacing.small + Spacing.extraSmall)
                .frame(maxWidth: .infinity)
            }
            .frame(minHeight: 89)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Its own fill: the swipe wrapper around it paints one only while the
        // row is held aside, and without this the card has none.
        .background(Color.surfaceCard)
        .clipShape(.rect(cornerRadius: CornerRadius.medium))
        .overlay {
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .strokeBorder(Color.outlineControl, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }

    private var heading: some View {
        HStack(spacing: Spacing.small) {
            Text(title)
                .foregroundStyle(Color.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
            WeekStatusChip(status: week.status)
                .layoutPriority(1)
        }
    }

    private var title: AttributedString {
        var number = AttributedString(L10n.weekNumberFormat(week.weekNumber) + " ")
        number.font = TextRole.body16.font(at: numberSize).weight(.medium)
        var range = AttributedString(L10n.weekRangeParens(dateRange))
        range.font = TextRole.body14.font(at: rangeSize)
        return number + range
    }

    private var footing: some View {
        HStack(spacing: Spacing.small) {
            // Stacked rather than side by side: two figures and the arrow do
            // not fit one line on a narrow phone.
            VStack(alignment: .leading, spacing: Spacing.small) {
                figure(L10n.daysCompletedFormat(
                    week.completedDays, week.totalDays, week.completionPercentage
                ))
                if let trained = week.trainedMinutes {
                    figure(L10n.weekTrainedFormat(Self.length(of: trained)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            CardArrow()
        }
    }

    private func figure(_ text: String) -> some View {
        Text(text)
            .font(.labelMedium)
            .foregroundStyle(Color.onSurface)
            .padding(.horizontal, Spacing.card)
            .padding(.vertical, Spacing.snug)
            .background(Color.surfaceSunken, in: .rect(cornerRadius: CornerRadius.medium))
    }

    // Minutes while there is less than an hour of them, hours and minutes after.
    static func length(of minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return L10n.minutes(minutes) }
        return rest == 0 ? L10n.hoursFormat(hours) : L10n.hoursMinutesFormat(hours, rest)
    }
}

#Preview {
    ScrollView {
        VStack(spacing: Spacing.screen) {
            ForEach(SampleWeeklyProgress.weeks.prefix(4)) { week in
                WeekProgressCard(week: week, dateRange: "Jul 21 – 27, 2025", onTap: {})
            }
        }
        .padding(Spacing.screen)
    }
}
