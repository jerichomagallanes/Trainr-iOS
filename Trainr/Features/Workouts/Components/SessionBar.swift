import SwiftUI

// A workout under way, wherever the plan is being looked at from: which one it
// is, how long it has been going, and the way back into it. It stands where
// "Start today's workout" does, because with a session open that is no longer
// the next thing to do. The whole bar is the one control.
struct SessionBar: View {
    let title: String
    let seconds: Int
    let onResume: () -> Void

    private var time: String { SessionClockUi.display(seconds) }

    var body: some View {
        Button(action: onResume) {
            VStack(spacing: 0) {
                Rectangle().fill(Color.brand).frame(height: 3)

                HStack(spacing: Spacing.tight) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: Spacing.extraSmall) {
                            Circle().fill(Color.brand).frame(width: 8, height: 8)
                            Text(L10n.sessionBarTitle.uppercased())
                                .font(.labelMedium)
                                .foregroundStyle(Color.onSurfaceMuted)
                        }
                        HStack(spacing: Spacing.tight) {
                            Text(time)
                                .font(.oneOff(24, .semibold))
                                // Figures of one width, so the time does not
                                // shuffle as it counts.
                                .monospacedDigit()
                                .foregroundStyle(Color.brandStrong)
                            Text(title)
                                .font(.body14)
                                .foregroundStyle(Color.onSurface)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(L10n.sessionBarResume)
                        .font(.labelLarge)
                        .foregroundStyle(Color.onBrand)
                        .padding(.horizontal, Spacing.card)
                        .frame(minWidth: 48, minHeight: 48)
                        .background(Color.brand, in: Capsule())
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.small)
            }
            .background(Color.surfaceRaised)
        }
        .buttonStyle(.plain)
        // One thing to read, and not read out again every second.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.sessionBarDescription(title, time))
        .accessibilityAddTraits(.isButton)
    }
}

#Preview {
    SessionBar(title: "Full Body Strength", seconds: 754, onResume: {})
}
