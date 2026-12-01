import Foundation
import Testing
@testable import Trainr

@Suite("Which movements are done back to back")
struct SupersetsTests {

    @Test("Supersets are lettered in the order they come in the workout")
    func letteredInOrder() {
        #expect(Supersets.letters([7, nil, 3, 7, 3]) == [0, nil, 1, 0, 1])
        #expect(Supersets.letter(0) == "A")
        #expect(Supersets.letter(1) == "B")
    }

    // The rest of it was removed, or cut from today: one movement is not a pair.
    @Test("A movement whose partners are gone gets no letter")
    func aLoneMovementHasNoLetter() {
        #expect(Supersets.letters([1, nil, 2, 2]) == [nil, nil, 0, 0])
        #expect(Supersets.letters([]).isEmpty)
    }
}
