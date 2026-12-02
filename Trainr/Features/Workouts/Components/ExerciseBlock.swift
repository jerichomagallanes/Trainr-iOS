import SwiftUI

// One movement of the workout: its name, how long to rest after each of its
// sets, and the sets themselves. Everything else about it (how it is done, the
// muscles, the video, what was done before) is on its own page, behind the name
// and the menu, so the sets being logged are what the screen is made of. The
// cautions stay here: they matter in the middle of a set.
struct ExerciseBlock: View {
    let exercise: ExerciseUi
    var units = UnitSystem.metric
    var isReadOnly = false
    // Swapping is for a movement with work still to do on a day still open.
    var offersAlternative = false
    let onOpen: () -> Void
    var onAlternative: () -> Void = {}
    var onRestChange: (Int) -> Void = { _ in }
    var onSetChanged: (ExerciseSet) -> Void = { _ in }
    var onAddSet: () -> Void = {}
    var onDeleteSet: (ExerciseSet) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            header

            if let letter = exercise.supersetLetter {
                SupersetTag(letter: letter)
            }

            ForEach(exercise.cautions, id: \.self) { caution in
                Label {
                    Text(caution.cautionText)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.body14)
                .foregroundStyle(Color.dangerInk)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            RestChip(seconds: exercise.restSeconds, isReadOnly: isReadOnly, onChoose: onRestChange)

            // Drawn even with no sets: gating it takes the Add set button away
            // with the last row, leaving a live day no way to get one back.
            ExerciseSetTable(
                measure: exercise.measure,
                sets: exercise.sets,
                previousSets: exercise.previousSets,
                units: units,
                onSetChanged: onSetChanged,
                onAddSet: onAddSet,
                onDeleteSet: onDeleteSet,
                isReadOnly: isReadOnly
            )
            .padding(.top, Spacing.extraSmall)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Button(action: onOpen) {
                Text(exercise.name)
                    .font(.sectionTitle)
                    .foregroundStyle(Color.brandStrong)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(exercise.isCompleted ? L10n.completed : "")

            Menu {
                Button(L10n.showHowToPerform, systemImage: "book", action: onOpen)
                if offersAlternative {
                    Button(L10n.needAnAlternative, systemImage: "arrow.triangle.swap", action: onAlternative)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .rotationEffect(.degrees(90))
                    .font(.oneOff(18, .semibold))
                    .foregroundStyle(Color.onSurface)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(L10n.exerciseMoreDescription(exercise.name))
        }
    }
}

// How long the rest after each set runs, on the movement itself: seen before
// the first set rather than discovered after it, and changed in one tap. It is
// the same stored rest the workout editor shows.
struct RestChip: View {
    let seconds: Int
    var isReadOnly = false
    let onChoose: (Int) -> Void

    var body: some View {
        if isReadOnly {
            face
                .accessibilityElement(children: .combine)
        } else {
            Menu {
                RestChoiceItems(seconds: seconds, onChoose: onChoose)
            } label: {
                face
            }
            .accessibilityLabel(L10n.restChangeDescription(RestChoice.text(seconds)))
        }
    }

    private var face: some View {
        Label {
            Text(L10n.restChipFormat(RestChoice.text(seconds)))
        } icon: {
            Image(systemName: "timer")
        }
        .font(.labelLarge)
        .foregroundStyle(Color.onSurface)
        .padding(.horizontal, Spacing.card)
        .frame(minHeight: 40)
        .background(Color.surfaceControl, in: .rect(cornerRadius: CornerRadius.medium))
        .contentShape(.rect)
    }
}

#Preview {
    ScrollView {
        VStack(alignment: .leading, spacing: Spacing.large) {
            ForEach(RoutineDetailModel.sampleState().routine.exercises) { exercise in
                ExerciseBlock(exercise: exercise, onOpen: {})
            }
        }
        .padding(Spacing.screen)
    }
}
