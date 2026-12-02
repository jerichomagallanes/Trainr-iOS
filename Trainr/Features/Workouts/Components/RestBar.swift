import SwiftUI

// The rest between two sets, pinned under the workout so it is in the same
// place whichever movement is on screen. It starts itself when a set is ticked
// and leaves when it runs out, so the only things to press are the ones that
// change it: less time, more time, or none. The figure is large because it is
// read from a bench, a step away from the phone.
struct RestBar: View {
    let rest: RestTimerUi
    let onTakeTime: () -> Void
    let onAddTime: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(spacing: Spacing.small) {
            GeometryReader { bar in
                Rectangle().fill(Color.brand)
                    .frame(width: bar.size.width * rest.fractionLeft)
            }
            .frame(height: 3)
            .background(Color.trackEmpty)

            // Read as one thing, and not announced every second: the end of
            // the rest is what is announced.
            Text(rest.clockFace)
                .font(.oneOff(56, .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.onSurface)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(L10n.restRemaining(rest.display))

            HStack(spacing: Spacing.tight) {
                action(L10n.restSubtractTime, label: L10n.restSubtractTimeDescription, filled: false, onTakeTime)
                action(L10n.restAddTime, label: L10n.restAddTimeDescription, filled: false, onAddTime)
                action(L10n.restSkip, label: L10n.restSkipDescription, filled: true, onSkip)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.small)
        }
        .background(Color.surfacePage)
        .overlay(alignment: .top) { Rectangle().fill(Color.raisedEdge).frame(height: 1) }
    }

    private func action(
        _ title: String, label: String, filled: Bool, _ action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.labelLarge)
                .foregroundStyle(filled ? Color.onBrand : Color.onSurface)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    filled ? Color.brandLarge : Color.surfaceControl,
                    in: .rect(cornerRadius: CornerRadius.medium)
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

#Preview {
    RestBar(
        rest: .started(exerciseID: nil, setNumber: 1, seconds: 90, from: Date()),
        onTakeTime: {},
        onAddTime: {},
        onSkip: {}
    )
}
