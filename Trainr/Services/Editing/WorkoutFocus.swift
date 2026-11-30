import Foundation

// What a workout is mostly about, in the words people name their own by.
nonisolated enum WorkoutFocus: Sendable, Equatable {
    case chest, back, shoulders, arms, core, legs, cardio, fullBody

    // A name for a workout nobody named: the one or two things it trains most,
    // counted in sets because that is what a session is made of. Offered,
    // never imposed; an empty answer leaves the caller to fall back on a plain
    // word. Ties keep the order the client put them in.
    static func of(_ exercises: [WorkoutExercise], catalog: any ExerciseCatalog) -> [WorkoutFocus] {
        var order: [WorkoutFocus] = []
        var sets: [WorkoutFocus: Int] = [:]
        for exercise in exercises {
            guard let focus = catalog[exercise.exerciseKey]?.primary.focus else { continue }
            if sets[focus] == nil { order.append(focus) }
            sets[focus, default: 0] += max(exercise.sets.count, 1)
        }
        return order.enumerated()
            .sorted { lhs, rhs in
                let (left, right) = (sets[lhs.element] ?? 0, sets[rhs.element] ?? 0)
                return left == right ? lhs.offset < rhs.offset : left > right
            }
            .prefix(named)
            .map(\.element)
    }

    private static let named = 2
}

extension WorkoutFocus: Hashable {}

private nonisolated extension MuscleGroup {
    var focus: WorkoutFocus? {
        switch region {
        case .chest: .chest
        case .back: .back
        case .shoulders: .shoulders
        case .arms: .arms
        case .core: .core
        case .quads, .hamstrings, .hips, .calves: .legs
        case .other:
            switch self {
            case .cardio: .cardio
            case .fullBody: .fullBody
            default: nil
            }
        }
    }
}
