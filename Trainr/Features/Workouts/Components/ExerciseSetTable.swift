import SwiftUI

// A floor rather than a fixed size, so larger text grows the row instead of
// clipping the number in it.
private let setRowHeight: CGFloat = 34

struct ExerciseSetTable: View {
    let measure: ExerciseMeasure
    let sets: [ExerciseSet]
    var previousSets: [ExerciseSet] = []
    var units = UnitSystem.metric
    let onSetChanged: (ExerciseSet) -> Void
    let onAddSet: () -> Void
    var onDeleteSet: (ExerciseSet) -> Void = { _ in }
    var isReadOnly = false
    // The workout editor: the numbers in the cells are what a set asks for,
    // not what was done, and nothing here can be ticked. A set already logged
    // is shown as the record it is and takes no edits.
    var isPlanning = false
    var canAddSet = true

    // Point sizes that hold text: the tick and the set number are illegible,
    // and then clipped, once the type outgrows them.
    @ScaledMetric(relativeTo: .subheadline) private var checkSize: CGFloat = 32
    @ScaledMetric(relativeTo: .subheadline) private var setColumnWidth: CGFloat = 34

    private var showsPrevious: Bool { !previousSets.isEmpty && !isPlanning }

    // Planning has no tick to give, so the column exists only where a logged
    // set needs somewhere to show that it is one.
    private var showsTick: Bool { !isPlanning || sets.contains(where: \.isCompleted) }

    // A logged set is a record, and a movement keeps at least one set: taking
    // the last away is removing the movement, which the editor has its own
    // control for.
    private func canDelete(_ set: ExerciseSet) -> Bool {
        !isReadOnly && (!isPlanning || (!set.isCompleted && sets.count > 1))
    }

    var body: some View {
        VStack(spacing: Spacing.small) {
            // The Add set button below is not tied to the headings either, so
            // deleting the last set leaves a live day a way back.
            if !sets.isEmpty {
                headings
            }
            ForEach(sets) { set in
                SwipeToDelete(
                    label: L10n.deleteSet,
                    enabled: canDelete(set),
                    onDelete: { onDeleteSet(set) },
                    content: {
                        SetRow(
                            measure: measure,
                            set: set,
                            checkSize: checkSize,
                            setColumnWidth: setColumnWidth,
                            previousText: showsPrevious
                                ? SetFormatting.previousCell(
                                    measure: measure,
                                    previous: previousSets.first { $0.setNumber == set.setNumber },
                                    units: units
                                )
                                : nil,
                            units: units,
                            isReadOnly: isReadOnly,
                            isPlanning: isPlanning,
                            showsTick: showsTick,
                            onSetChanged: onSetChanged
                        )
                    }
                )
                // Keyed to the set, so a renumbered survivor cannot inherit a
                // dismissed row's state.
                .id(set.id)
            }
            if !isReadOnly && canAddSet {
                addSetButton
            }
        }
    }

    private var headings: some View {
        HStack(spacing: 0) {
            ColumnLabel(L10n.setColumn).frame(width: setColumnWidth)
            if showsPrevious {
                ColumnLabel(L10n.previousColumn).frame(maxWidth: .infinity)
            }
            if measure == .weightAndReps {
                ColumnLabel(units == .imperial ? L10n.weightColumnLbs : L10n.weightColumn)
                    .frame(maxWidth: .infinity)
            }
            ColumnLabel(measure == .duration ? L10n.timeColumn : L10n.repsColumn)
                .frame(maxWidth: .infinity)
            if showsTick {
                Image(systemName: "checkmark")
                    .font(.labelSmall)
                    .foregroundStyle(Color.onSurfaceMuted)
                    .frame(width: checkSize)
                    .accessibilityHidden(true)
            }
        }
    }

    private var addSetButton: some View {
        Button(action: onAddSet) {
            Label(L10n.addSet, systemImage: "plus")
                .font(.labelLarge)
                .foregroundStyle(Color.onSurface)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.surfaceControl, in: .rect(cornerRadius: CornerRadius.medium))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct ColumnLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        // Capitals on screen, the word itself to a screen reader, which would
        // otherwise spell some of them out.
        Text(text.uppercased())
            .font(.labelSmall)
            .foregroundStyle(Color.onSurfaceMuted)
            .multilineTextAlignment(.center)
            .accessibilityLabel(text)
    }
}

private struct SetRow: View {
    let measure: ExerciseMeasure
    let set: ExerciseSet
    let checkSize: CGFloat
    let setColumnWidth: CGFloat
    let previousText: String?
    let units: UnitSystem
    let isReadOnly: Bool
    var isPlanning = false
    var showsTick = true
    let onSetChanged: (ExerciseSet) -> Void

    @State private var outOfRange: String?

    // While planning, a logged row reads back what was done and takes nothing.
    private var isRecord: Bool { isPlanning && set.isCompleted }
    // In the workout a ticked row is done: it reads as what was lifted, in
    // full, and is unticked to be changed.
    private var isTicked: Bool { !isPlanning && set.isCompleted }
    private var isLocked: Bool { isReadOnly || isRecord || isTicked }
    private var writesTargets: Bool { isPlanning && !isRecord }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("\(set.setNumber)")
                    .font(.labelLarge)
                    .foregroundStyle(Color.onSurface)
                    .frame(minWidth: setColumnWidth)
                    .accessibilityLabel(L10n.setNumberLabel("\(set.setNumber)"))

                if let previousText {
                    Text(previousText)
                        .font(.body12)
                        .foregroundStyle(Color.onSurfaceMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }

                if measure == .weightAndReps {
                    weightCell
                        .frame(maxWidth: .infinity)
                }

                measureCell
                    .frame(maxWidth: .infinity)

                if showsTick {
                    if isPlanning && !set.isCompleted {
                        Color.clear.frame(width: checkSize, height: 1)
                    } else {
                        tick
                    }
                }
            }
            .padding(.vertical, isTicked ? Spacing.extraSmall : 0)
            .background(
                isTicked ? Color.statusDone.opacity(0.22) : Color.clear,
                in: .rect(cornerRadius: CornerRadius.small)
            )
            FieldError(message: outOfRange)
        }
    }

    private var weightCell: some View {
        NumberCell(
            value: (writesTargets ? set.targetWeightKg : set.actualWeightKg)
                .map { SetFormatting.weight($0, in: units) },
            isDone: isTicked,
            placeholder: writesTargets
                ? nil : set.targetWeightKg.map { SetFormatting.weight($0, in: units) },
            column: L10n.setWeightCell(
                "\(set.setNumber)",
                units == .imperial ? L10n.weightUnitPounds : L10n.weightUnitKilograms
            ),
            isDecimal: true,
            rangeMessage: L10n.valueRangeHint(
                L10n.weightLabel,
                "\(NumberRules.lowestWeight)",
                "\(NumberRules.maxWeight(in: units)) "
                    + (units == .imperial ? L10n.weightColumnLbs : L10n.weightColumn)
            ),
            check: { NumberRules.weight($0, in: units) },
            isReadOnly: isLocked,
            onChange: { entered in
                var changed = set
                let kilograms = entered
                    .flatMap(Double.init)
                    .map { WeightUnit.kilograms($0, in: units) }
                if writesTargets {
                    changed.targetWeightKg = kilograms
                } else {
                    changed.actualWeightKg = kilograms
                }
                onSetChanged(changed)
            },
            onOutOfRange: { outOfRange = $0 }
        )
    }

    @ViewBuilder
    private var tick: some View {
        // A ticked row's numbers are locked, but its tick is how it is
        // unticked, so only a record keeps the tick from being pressed.
        if isReadOnly || isRecord {
            tickMark
                .accessibilityLabel(set.isCompleted ? L10n.completed : L10n.notCompleted)
        } else {
            Button {
                var changed = set
                changed.isCompleted.toggle()
                onSetChanged(changed)
            } label: {
                tickMark.contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.setComplete)
            .accessibilityAddTraits(.isToggle)
            .accessibilityValue(set.isCompleted ? L10n.completed : L10n.notCompleted)
        }
    }

    private var tickMark: some View {
        Image(systemName: "checkmark")
            .font(.oneOff(15, .bold))
            .foregroundStyle(set.isCompleted ? Color.onStatus : Color.onSurfaceMuted)
            .frame(width: checkSize, height: checkSize)
            .background(
                set.isCompleted ? Color.statusDone : Color.surfaceControl,
                in: .rect(cornerRadius: CornerRadius.small)
            )
    }

    @ViewBuilder
    private var measureCell: some View {
        switch measure {
        case .duration:
            DurationCell(
                seconds: writesTargets ? set.targetSeconds : set.actualSeconds,
                placeholderSeconds: writesTargets ? nil : set.targetSeconds,
                isDone: isTicked,
                column: L10n.setTimeCell("\(set.setNumber)"),
                rangeMessage: L10n.valueRangeHint(
                    L10n.timeColumn,
                    SetFormatting.seconds(NumberRules.lowestSeconds),
                    SetFormatting.seconds(NumberRules.maxSeconds)
                ),
                isReadOnly: isLocked,
                onChange: { entered in
                    var changed = set
                    if writesTargets {
                        changed.targetSeconds = entered
                    } else {
                        changed.actualSeconds = entered
                    }
                    onSetChanged(changed)
                },
                onOutOfRange: { outOfRange = $0 }
            )
        default:
            NumberCell(
                value: (writesTargets ? set.targetReps : set.actualReps).map(String.init),
                isDone: isTicked,
                placeholder: writesTargets ? nil : set.targetReps.map(String.init),
                column: L10n.setRepsCell("\(set.setNumber)"),
                isDecimal: false,
                rangeMessage: L10n.valueRangeHint(
                    L10n.repsColumn, "\(NumberRules.lowestReps)", "\(NumberRules.maxReps)"
                ),
                check: NumberRules.reps,
                isReadOnly: isLocked,
                onChange: { entered in
                    var changed = set
                    if writesTargets {
                        changed.targetReps = entered.flatMap(Int.init)
                    } else {
                        changed.actualReps = entered.flatMap(Int.init)
                    }
                    onSetChanged(changed)
                },
                onOutOfRange: { outOfRange = $0 }
            )
        }
    }
}

// The target is the placeholder rather than the value, so an untouched row
// shows what was asked for without claiming you did it.
private struct NumberCell: View {
    let value: String?
    var isDone = false
    let placeholder: String?
    let column: String
    let isDecimal: Bool
    let rangeMessage: String
    let check: (String) -> NumberEntry
    var isReadOnly = false
    let onChange: (String?) -> Void
    let onOutOfRange: (String?) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if isReadOnly {
            LoggedCell(value: value, placeholder: placeholder, isDone: isDone)
        } else {
            field
        }
    }

    private var field: some View {
        TextField(placeholder ?? "", text: $text)
            .font(.body14)
            .foregroundStyle(Color.onSurface)
            .multilineTextAlignment(.center)
            .keyboardType(isDecimal ? .decimalPad : .numberPad)
            .focused($isFocused)
            .keyboardDone(whenFocused: isFocused) { isFocused = false }
            .frame(minHeight: setRowHeight)
            .frame(maxWidth: .infinity)
            .overlay {
                RoundedRectangle(cornerRadius: CornerRadius.small)
                    .strokeBorder(Color.outlineControl, lineWidth: 1)
            }
            .padding(.horizontal, Spacing.extraSmall)
            .accessibilityLabel(
                SetFormatting.cellLabel(column: column, value: value, target: placeholder)
            )
            .accessibilityValue(text)
            .onAppear { text = value ?? "" }
            // The same number written another way is not a correction: "22." and
            // "22.50" both hold 22.5, and rewriting the field would eat the
            // keystroke after them.
            .onChange(of: value) { _, latest in
                if Double(latest ?? "") != Double(text) { text = latest ?? "" }
            }
            .onChange(of: text) { previous, typed in
                guard typed != value ?? "" else { return }
                judge(typed, against: previous)
            }
    }

    private func judge(_ typed: String, against previous: String) {
        let held = NumberRules.holding(current: previous, proposed: typed, check)
        onOutOfRange(held.saysRange ? rangeMessage : nil)
        if held.text == typed {
            onChange(typed.isEmpty ? nil : typed)
        } else {
            text = held.text
        }
    }
}

// Digits fill in from the seconds end ("500" is 5:00), shown as m:ss to match
// the exercise timer, stored as seconds.
private struct DurationCell: View {
    let seconds: Int?
    let placeholderSeconds: Int?
    var isDone = false
    let column: String
    let rangeMessage: String
    var isReadOnly = false
    let onChange: (Int?) -> Void
    let onOutOfRange: (String?) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var face: String { seconds.map(SetFormatting.seconds) ?? "" }

    var body: some View {
        if isReadOnly {
            LoggedCell(
                value: seconds.map(SetFormatting.seconds),
                placeholder: placeholderSeconds.map(SetFormatting.seconds),
                isDone: isDone
            )
        } else {
            field
        }
    }

    private var field: some View {
        TextField(placeholderSeconds.map(SetFormatting.seconds) ?? "", text: $text)
            .onChange(of: text) { previous, typed in
                guard typed != face else { return }
                judge(typed, against: previous)
            }
        .font(.body14)
        .foregroundStyle(Color.onSurface)
        .multilineTextAlignment(.center)
        .keyboardType(.numberPad)
        .focused($isFocused)
        .keyboardDone(whenFocused: isFocused) { isFocused = false }
        .frame(minHeight: setRowHeight)
        .frame(maxWidth: .infinity)
        .overlay {
            RoundedRectangle(cornerRadius: CornerRadius.small)
                .strokeBorder(Color.outlineControl, lineWidth: 1)
        }
        .padding(.horizontal, Spacing.extraSmall)
        .accessibilityLabel(SetFormatting.cellLabel(
            column: column,
            value: seconds.map(SetFormatting.seconds),
            target: placeholderSeconds.map(SetFormatting.seconds)
        ))
        .accessibilityValue(text)
        .onAppear { text = face }
        // The row keeps its id when the stored seconds are rewritten, so
        // onAppear alone leaves a stale time. Only on disagreement, so a
        // write-back never interrupts typing.
        .onChange(of: seconds) { _, latest in
            if SetFormatting.secondsFromDigits(text) != latest {
                text = latest.map(SetFormatting.seconds) ?? ""
            }
        }
    }

    private func judge(_ typed: String, against previous: String) {
        let held = NumberRules.holding(current: previous, proposed: typed, NumberRules.duration)
        onOutOfRange(held.saysRange ? rangeMessage : nil)

        // Written back as the digits that were typed rather than as the seconds
        // they add up to: rewriting "63" to the 1:03 it holds would land the
        // next digit in the minutes and read 10:30 instead of 6:30.
        let shown = SetFormatting.clockFace(held.text)
        if shown != text { text = shown }

        let total = SetFormatting.secondsFromDigits(shown)
        if total != seconds { onChange(total) }
    }
}

// A record shows what was logged and keeps the prescription muted behind it,
// the way the field it stands in for reads. A set ticked in the workout was
// done at what it shows, typed or prescribed, so it reads in full.
private struct LoggedCell: View {
    let value: String?
    let placeholder: String?
    var isDone = false

    var body: some View {
        Text(value ?? placeholder ?? "")
            .font(isDone ? .labelLarge : .body14)
            .foregroundStyle(value == nil && !isDone ? Color.onSurfaceMuted : Color.onSurface)
            .multilineTextAlignment(.center)
            .frame(minHeight: setRowHeight)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Spacing.extraSmall)
    }
}
