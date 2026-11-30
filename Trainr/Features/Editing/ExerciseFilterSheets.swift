import SwiftUI

// The same pictured chips the setup screen asks about equipment with, so the
// question looks like the one already answered there.
struct EquipmentFilterSheet: View {
    let chosen: Set<Equipment>
    let countFor: (Set<Equipment>) -> Int
    let onApply: (Set<Equipment>) -> Void

    @State private var pending: Set<Equipment> = []

    var body: some View {
        FilterSheet(
            title: L10n.pickerEquipmentTitle,
            count: countFor(pending),
            onClear: { pending = [] },
            onApply: { onApply(pending) },
            content: {
                EquipmentChoiceGrid(
                    options: Equipment.allCases.map { ($0, $0.displayName) },
                    isSelected: { pending.contains($0) },
                    onTap: { pending.formSymmetricDifference([$0]) }
                )
            }
        )
        .onAppear { pending = chosen }
    }
}

struct MuscleFilterSheet: View {
    let chosen: Set<MuscleGroup>
    let countFor: (Set<MuscleGroup>) -> Int
    let onApply: (Set<MuscleGroup>) -> Void

    @State private var pending: Set<MuscleGroup> = []

    var body: some View {
        FilterSheet(
            title: L10n.pickerMusclesTitle,
            count: countFor(pending),
            onClear: { pending = [] },
            onApply: { onApply(pending) },
            content: {
                ForEach(MuscleSections.all, id: \.0) { heading, muscles in
                    Text(heading)
                        .font(.labelLarge)
                        .foregroundStyle(Color.onSurfaceMuted)
                        .padding(.top, Spacing.small)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(stride(from: 0, to: muscles.count, by: 2)), id: \.self) { start in
                        HStack(spacing: Spacing.tight) {
                            ForEach(muscles[start..<min(start + 2, muscles.count)], id: \.self) { muscle in
                                ToggleChip(
                                    text: muscle.displayText,
                                    isSelected: pending.contains(muscle),
                                    height: ComponentHeight.medium,
                                    horizontalPadding: Spacing.tight,
                                    fillsWidth: true
                                ) {
                                    pending.formSymmetricDifference([muscle])
                                }
                            }
                            if start + 1 >= muscles.count {
                                Color.clear.frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
        )
        .onAppear { pending = chosen }
    }
}

// Choices are held here until the button is pressed, and the button says what
// pressing it will show: a filter that turns out to match nothing is found out
// before the list is emptied, not after.
private struct FilterSheet<Content: View>: View {
    let title: String
    let count: Int
    let onClear: () -> Void
    let onApply: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.screenTitle)
                .foregroundStyle(Color.onSurface)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.large)
                .padding(.bottom, Spacing.medium)

            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.tight) { content }
                    .padding(.horizontal, Spacing.screen)
                    .padding(.bottom, Spacing.medium)
            }

            HStack(spacing: Spacing.tight) {
                PrimaryButton(title: L10n.pickerClear, isPrimary: false, action: onClear)
                PrimaryButton(title: L10n.pickerShowCount(count), isEnabled: count > 0, action: onApply)
            }
            .padding(Spacing.large)
        }
        .background(Color.surfaceCard)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

// Grouped the way a body is talked about in a gym, not in the order the enum
// happens to list them.
enum MuscleSections {
    static var all: [(String, [MuscleGroup])] {
        [
            (L10n.pickerMusclesUpper, [
                .chest, .shoulders, .biceps, .triceps, .forearms, .lats, .upperBack, .traps, .neck
            ]),
            (L10n.pickerMusclesCore, [.abdominals, .lowerBack]),
            (L10n.pickerMusclesLower, [
                .quadriceps, .hamstrings, .glutes, .calves, .abductors, .adductors
            ]),
            (L10n.pickerMusclesOther, [.cardio, .fullBody, .other])
        ]
    }
}
