import SwiftUI

// The same words on every movement of a superset, so the pair is read as a
// pair wherever its cards happen to sit. The letter tells two supersets apart
// without asking colour to do it.
struct SupersetTag: View {
    let letter: Int

    var body: some View {
        Text(L10n.supersetLabel(Supersets.letter(letter)).uppercased())
            .font(.labelMedium)
            .foregroundStyle(Color.onSurfaceEmphasis)
            .padding(.horizontal, Spacing.small)
            .padding(.vertical, 2)
            .background(Color.surfaceEmphasis, in: RoundedRectangle(cornerRadius: CornerRadius.small))
    }
}

#Preview {
    SupersetTag(letter: 0).padding()
}
