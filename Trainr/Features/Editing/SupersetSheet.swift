import SwiftUI

// Every other movement in the workout, to be done back to back with the one
// the sheet was opened on. One that is already in a superset says which, since
// choosing it joins that superset rather than starting another.
struct SupersetSheet: View {
    let of: DraftExercise
    let exercises: [DraftExercise]
    let onPick: (UUID) -> Void
    let onDismiss: () -> Void

    var body: some View {
        let letters = Supersets.letters(of: exercises.map(\.exercise))
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(L10n.supersetSheetTitle)
                    .font(.oneOff(20, .semibold))
                    .foregroundStyle(Color.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.supersetSheetHint(of.exercise.name))
                    .font(.body14)
                    .foregroundStyle(Color.onSurfaceMuted)
                ForEach(Array(exercises.enumerated()), id: \.element.id) { index, other in
                    if other.id != of.id {
                        OptionRow(
                            title: other.exercise.name,
                            description: letters[index].map { L10n.supersetLabel(Supersets.letter($0)) }
                        ) {
                            onPick(other.id)
                        }
                    }
                }
                QuietAction(title: L10n.cancel, action: onDismiss)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.large)
            .padding(.bottom, Spacing.large)
        }
        .background(Color.surfaceCard)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
