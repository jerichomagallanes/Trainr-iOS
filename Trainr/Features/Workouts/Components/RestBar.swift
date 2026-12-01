import SwiftUI

// The rest between two sets, pinned under the workout so it is in the same
// place whichever movement is on screen. It starts itself when a set is ticked
// and leaves when it runs out, so the only things to press are the two that
// change it: more time, or none.
struct RestBar: View {
    let rest: RestTimerUi
    let onAddTime: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { bar in
                Rectangle().fill(Color.brand)
                    .frame(width: bar.size.width * rest.fractionLeft)
            }
            .frame(height: 3)
            .background(Color.trackEmpty)

            HStack(spacing: Spacing.tight) {
                // Read as one thing, and not announced every second: the end
                // of the rest is what is announced.
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.restTitle.uppercased())
                        .font(.labelMedium)
                        .foregroundStyle(Color.onSurfaceMuted)
                    Text(rest.display)
                        .font(.oneOff(24, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.brandStrong)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L10n.restRemaining(rest.display))

                action(L10n.restAddTime, label: L10n.restAddTimeDescription, filled: false, onAddTime)
                action(L10n.restSkip, label: L10n.restSkipDescription, filled: true, onSkip)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Color.surfaceRaised)
    }

    private func action(
        _ title: String, label: String, filled: Bool, _ action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.labelLarge)
                .foregroundStyle(filled ? Color.onBrand : Color.onSurface)
                .padding(.horizontal, Spacing.card)
                .frame(minWidth: 48, minHeight: 48)
                .background(filled ? Color.brand : Color.clear, in: Capsule())
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

#Preview {
    RestBar(
        rest: .started(exerciseID: nil, setNumber: 1, seconds: 90, from: Date()),
        onAddTime: {},
        onSkip: {}
    )
}
