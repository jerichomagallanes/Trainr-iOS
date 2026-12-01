import Foundation

// The catalog as someone choosing a movement reads it: by name, by what they
// have, and by what they want to train.
nonisolated struct ExerciseLibrary: Sendable {

    private let catalog: any ExerciseCatalog

    init(catalog: any ExerciseCatalog) {
        self.catalog = catalog
    }

    // Every word typed has to be in the name, in any order, so "press incline"
    // finds an incline press. A name that starts with what was typed comes
    // before one that only contains it; after that the list is alphabetical,
    // which is the one order nobody has to learn.
    func matching(
        _ query: String = "",
        equipment: Set<Equipment> = [],
        muscles: Set<MuscleGroup> = []
    ) -> [CatalogExercise] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let typed = words.joined(separator: " ")
        return (catalog.own + catalog.all)
            .filter { equipment.isEmpty || equipment.contains($0.equipment) }
            .filter { muscles.isEmpty || muscles.contains($0.primary) }
            .filter { exercise in
                let name = exercise.name.lowercased()
                return words.allSatisfy { name.contains($0) }
            }
            .sorted { lhs, rhs in
                let (left, right) = (lhs.name.lowercased(), rhs.name.lowercased())
                let leads = (
                    !typed.isEmpty && left.hasPrefix(typed), !typed.isEmpty && right.hasPrefix(typed)
                )
                return leads.0 == leads.1 ? left < right : leads.0
            }
    }

    // What could stand in for a movement in the plan: the same muscle, or the
    // same pattern where both are compound lifts, done with what the client
    // owns and measured the way the original is. The rule today's adjustment
    // picks a substitute by, offered as a short list instead of one answer
    // because here the client is choosing for every week, not for one bad day.
    func alternatives(
        to key: String,
        owned: Set<Equipment>,
        injuries: [Injury],
        taken: Set<String>
    ) -> [CatalogExercise] {
        guard let target = catalog[key] else { return [] }
        let eligible = catalog.all.filter {
            $0.key != target.key && !taken.contains($0.key) && $0.isAvailable(with: owned)
                && !InjuryGuard.excludes($0, for: injuries)
                && Self.interchangeable(target.measure).contains($0.measure)
                && ($0.primary == target.primary
                    || ($0.pattern == target.pattern && $0.role == .compound))
        }
        return Array(eligible.sorted { lhs, rhs in
            Self.rank(lhs, against: target) < Self.rank(rhs, against: target)
        }.prefix(Self.alternativeCount))
    }

    // Closest first, then the same measure, then the staples, then whatever
    // shares the most of what the original also works; the key settles the rest.
    private struct Rank: Comparable {
        let order: [Int]
        let key: String

        static func < (lhs: Rank, rhs: Rank) -> Bool {
            lhs.order == rhs.order ? lhs.key < rhs.key : lhs.order.lexicographicallyPrecedes(rhs.order)
        }
    }

    private static func rank(_ candidate: CatalogExercise, against target: CatalogExercise) -> Rank {
        let closeness = if candidate.primary == target.primary && candidate.pattern == target.pattern {
            0
        } else if candidate.primary == target.primary {
            1
        } else {
            2
        }
        return Rank(
            order: [
                closeness,
                candidate.measure == target.measure ? 0 : 1,
                candidate.staple ? 0 : 1,
                -candidate.secondary.count(where: target.secondary.contains)
            ],
            key: candidate.key
        )
    }

    // A rep target transfers between a loaded and an unloaded movement; a hold
    // measured in seconds does not become one measured in reps.
    private static func interchangeable(_ measure: ExerciseMeasure) -> Set<ExerciseMeasure> {
        measure == .duration ? [.duration] : [.reps, .weightAndReps]
    }

    private static let alternativeCount = 5
}
