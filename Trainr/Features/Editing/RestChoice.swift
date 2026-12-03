import SwiftUI

nonisolated enum RestChoice {

    // The lengths anyone rests for, in the steps anyone counts them in.
    // Whatever a movement already has is offered too, so a rest the plan
    // worked out is never missing from its own list.
    static func choices(including current: Int) -> [Int] {
        Array(Set(standard + [current])).sorted()
    }

    private static let standard = [0, 15, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300]

    static func text(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let left = seconds % 60
        if seconds <= 0 { return L10n.restOff }
        if minutes == 0 { return L10n.restSecondsFormat(left) }
        if left == 0 { return L10n.restMinutesFormat(minutes) }
        return L10n.restMinutesSecondsFormat(minutes, left)
    }
}

// One row that says what the rest is and changes it: tap, choose, done.
struct RestChoiceRow: View {
    let seconds: Int
    let onChoose: (Int) -> Void

    var body: some View {
        Menu {
            RestChoiceItems(seconds: seconds, onChoose: onChoose)
        } label: {
            HStack(spacing: Spacing.extraSmall) {
                Image(systemName: "clock")
                    .font(.body14)
                    .foregroundStyle(Color.onSurfaceMuted)
                Text(L10n.restBetweenSets)
                    .font(.body14)
                    .foregroundStyle(Color.onSurfaceMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(RestChoice.text(seconds))
                    .font(.labelMedium)
                    .foregroundStyle(Color.onSurface)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.oneOff(12, .semibold))
                    .foregroundStyle(Color.onSurface)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel(L10n.restChangeDescription(RestChoice.text(seconds)))
    }
}

// The lengths to choose from, with the current one ticked: the same list in
// the editor's row and on the workout's rest chip.
struct RestChoiceItems: View {
    let seconds: Int
    let onChoose: (Int) -> Void

    var body: some View {
        ForEach(RestChoice.choices(including: seconds), id: \.self) { choice in
            Button {
                onChoose(choice)
            } label: {
                if choice == seconds {
                    Label(RestChoice.text(choice), systemImage: "checkmark")
                } else {
                    Text(RestChoice.text(choice))
                }
            }
        }
    }
}
