import SwiftUI

struct WorkoutDayCard: View {

    // The equipment line is one AttributedString in two weights, so its label
    // size is read here rather than set by a modifier.
    @ScaledMetric(relativeTo: .subheadline) private var labelSize = TextRole.labelMedium.size
    @Environment(\.dynamicTypeSize) private var textSize
    let weekday: String
    let day: WorkoutDay
    var isMissed = false
    var isPartlyDone = false
    var finishedEarly = false
    var isAdjusted = false
    // Nil while the stored day is unadjusted, when its own columns still say
    // what the session is.
    var derived: DerivedDay?
    // What can be done to this workout as part of the plan. Nil on a card
    // nothing can be done to, so the header never carries a control that
    // opens onto nothing.
    var menu: DayMenuActions?
    let onTap: () -> Void

    // A set ticked is a workout begun. The stored status only moves once a
    // whole exercise is finished, and a card reading "Not started" over a bar
    // that says a workout is in progress would be two answers to one question.
    private var status: WorkoutStatus {
        day.status == .notStarted && day.hasPerformedWork ? .inProgress : day.status
    }

    private var headerIsDark: Bool { status != .notStarted }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                header
                Divider().overlay(Color.outlineControl)
                details
            }
            // Without this the button answers only where its labels are opaque.
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .clipShape(.rect(cornerRadius: CornerRadius.medium))
        .overlay {
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .strokeBorder(Color.outlineControl, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        // Over the card rather than inside its button: a control inside a
        // button's label is part of that button, and tapping it would open
        // the workout.
        .overlay(alignment: .topTrailing) {
            if let menu {
                DayMenu(
                    label: L10n.planDayOptions(day.title),
                    tint: headerIsDark ? .onSurfaceEmphasis : .onSurface,
                    actions: menu
                )
                .padding(.top, Spacing.extraSmall)
                .padding(.trailing, Spacing.extraSmall)
            }
        }
    }

    private var header: some View {
        headerLayout {
            VStack(alignment: .leading, spacing: 0) {
                Text(weekday)
                    .font(.sectionTitle)
                Text(day.title)
                    .font(.body14)
            }
            .foregroundStyle(headerIsDark ? Color.onSurfaceEmphasis : Color.onSurface)
            .frame(maxWidth: .infinity, alignment: .leading)

            WorkoutStatusChip(
                status: status, isMissed: isMissed, isPartlyDone: isPartlyDone,
                finishedEarly: finishedEarly, isAdjusted: isAdjusted,
                hasPerformedWork: day.hasPerformedWork
            )
            .layoutPriority(1)
        }
        .padding(Spacing.card)
        // Room for the menu that sits over this corner.
        .padding(.trailing, menu == nil ? 0 : DayMenu.reservedWidth)
        .background(headerIsDark ? Color.surfaceEmphasis : Color.surfaceCard)
        .overlay(alignment: .top) {
            if headerIsDark {
                Rectangle().fill(Color.accentRule).frame(height: 3)
            }
        }
    }

    // For a workout that is over and was timed, what it took is the number
    // worth reading, so it stands where the length the plan gave the day did.
    private var length: String {
        guard let took = SessionClockUi.of(day)?.tookMinutes else {
            return L10n.minutes(derived?.minutes ?? day.duration)
        }
        return L10n.sessionTookFormat(L10n.minutes(took))
    }

    private var details: some View {
        HStack(spacing: Spacing.small) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Label {
                    Text(length)
                        .font(.body14)
                        .foregroundStyle(Color.onSurfaceStrong)
                } icon: {
                    Image(systemName: "clock")
                        .foregroundStyle(Color.onSurface)
                }
                .font(.body14)

                Text(L10n.exercisesCount(derived?.exerciseCount ?? day.exerciseCount))
                    .font(.labelLarge)
                    .foregroundStyle(Color.onSurface)
                    .padding(.horizontal, Spacing.small)
                    .padding(.vertical, Spacing.hairline)
                    .background(Color.surfaceSunken, in: .rect(cornerRadius: CornerRadius.small))

                if !equipment.isEmpty {
                    Text(equipmentLine)
                        .font(.body14)
                        .foregroundStyle(Color.onSurface)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            CardArrow()
        }
        .padding(Spacing.card)
        .background(Color.surfaceCard)
    }

    private var headerLayout: AnyLayout {
        Self.sharesARow(at: textSize)
            ? AnyLayout(HStackLayout(alignment: .top))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.small))
    }

    // The chip keeps the width it asks for so its own label is never squeezed
    // to a column of letters. Past this point it asks for more of the row than
    // the weekday beside it has words to spare, which is how "Thursday" came to
    // be drawn as "Thursd / ay"; from there the two take a line each.
    static func sharesARow(at size: DynamicTypeSize) -> Bool { !size.isAccessibilitySize }

    private var equipment: [String] { derived?.equipment ?? day.equipment }

    private var equipmentLine: AttributedString {
        EquipmentLine.text(equipment, labelFont: TextRole.labelMedium.font(at: labelSize))
    }
}

#Preview {
    ScrollView {
        VStack(spacing: Spacing.medium) {
            ForEach(Array(SampleWorkoutData.weekOne.workoutDays.enumerated()), id: \.element.id) { index, day in
                WorkoutDayCard(
                    weekday: ["Monday", "Wednesday", "Friday"][index % 3],
                    day: day,
                    onTap: {}
                )
            }
        }
        .padding(Spacing.medium)
    }
}
