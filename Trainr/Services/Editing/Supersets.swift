import Foundation

// Which movements are done back to back, as a screen shows it: lettered in the
// order the supersets come in the workout, A first. A movement whose partners
// are all gone, cut from today or removed, is on its own again and gets no
// letter, so a label never points at something that is not there.
nonisolated enum Supersets {

    // One entry per exercise, in the same order: the index of its superset's
    // letter, or nil when it is not in one.
    static func letters(_ groups: [Int?]) -> [Int?] {
        var sizes: [Int: Int] = [:]
        for group in groups.compactMap({ $0 }) { sizes[group, default: 0] += 1 }
        var order: [Int] = []
        for group in groups.compactMap({ $0 }) where (sizes[group] ?? 0) > 1 && !order.contains(group) {
            order.append(group)
        }
        return groups.map { group in group.flatMap { order.firstIndex(of: $0) } }
    }

    static func letters(of exercises: [WorkoutExercise]) -> [Int?] {
        letters(exercises.map(\.supersetGroup))
    }

    static func letter(_ index: Int) -> String {
        String(UnicodeScalar(UInt8(65 + index % 26)))
    }
}
