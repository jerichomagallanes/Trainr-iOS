import SwiftUI

// Order is changed on a list of names, not on the cards: a card is a screen
// tall once it has five sets in it, and moving one past three others would be
// a drag across most of a workout. Here every movement is one short row.
//
// There is one way to move a row, and it is the handle the system draws: the
// same one every list on the phone is reordered by, with VoiceOver's own move
// actions behind it. Arrows beside it would be a second answer to the same
// question.
struct ReorderExercisesSheet: View {

    let exercises: [DraftExercise]
    let onMove: (Int, Int) -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Spacing.extraSmall) {
                Text(L10n.editorReorder)
                    .font(.screenTitle)
                    .foregroundStyle(Color.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.editorReorderHint)
                    .font(.body14)
                    .foregroundStyle(Color.onSurfaceMuted)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.large)

            List {
                ForEach(Array(exercises.enumerated()), id: \.element.id) { index, draft in
                    HStack(spacing: Spacing.tight) {
                        Text("\(index + 1)")
                            .font(.labelLarge)
                            .foregroundStyle(Color.onSurfaceMuted)
                        Text(draft.exercise.name)
                            .font(.body16)
                            .foregroundStyle(Color.onSurface)
                    }
                    // Read as the movement, so the handle beside it is
                    // "Reorder Goblet Squats" and not "Reorder 1".
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(draft.exercise.name)
                    .listRowInsets(.init(
                        top: Spacing.small, leading: Spacing.screen,
                        bottom: Spacing.small, trailing: Spacing.screen
                    ))
                    .listRowBackground(Color.surfaceCard)
                }
                .onMove(perform: move)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // Always on: the sheet exists to reorder, so there is no mode to
            // enter first. With nothing to delete, the handle is all it shows.
            .environment(\.editMode, .constant(.active))

            PrimaryButton(title: L10n.done, action: onDone)
                .padding(Spacing.large)
        }
        .background(Color.surfaceCard)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // The list reports where the row would be inserted in the list as it
    // stood, which is one past where it ends up when it is moved down.
    private func move(from source: IndexSet, to destination: Int) {
        guard let from = source.first else { return }
        onMove(from, destination > from ? destination - 1 : destination)
    }
}

#Preview {
    Color.surfacePage.sheet(isPresented: .constant(true)) {
        ReorderExercisesSheet(
            exercises: WorkoutDraft(SampleWorkoutData.weekOne.workoutDays[0]).exercises,
            onMove: { _, _ in },
            onDone: {}
        )
    }
}
