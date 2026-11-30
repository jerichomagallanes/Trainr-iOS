import Foundation

// The best a client has done at one movement, read off what they logged.
// Every number here was performed; none is a target.
nonisolated struct ExerciseRecords: Equatable, Sendable {
    var heaviest: PerformedSet?
    // The set that implies the highest single, and what that single would be.
    var strongest: PerformedSet?
    var estimatedOneRepMaxKg: Double?
    // The most weight moved in one set: load times reps.
    var biggest: PerformedSet?
    var mostReps: Int?
    var longestSeconds: Int?

    var isEmpty: Bool { heaviest == nil && mostReps == nil && longestSeconds == nil }

    init(
        heaviest: PerformedSet? = nil, strongest: PerformedSet? = nil,
        estimatedOneRepMaxKg: Double? = nil, biggest: PerformedSet? = nil,
        mostReps: Int? = nil, longestSeconds: Int? = nil
    ) {
        self.heaviest = heaviest
        self.strongest = strongest
        self.estimatedOneRepMaxKg = estimatedOneRepMaxKg
        self.biggest = biggest
        self.mostReps = mostReps
        self.longestSeconds = longestSeconds
    }

    init(_ sessions: [ExerciseSession]) {
        let sets = sessions.flatMap(\.sets)
        let loaded = sets.filter { ($0.weightKg ?? 0) > 0 && ($0.reps ?? 0) > 0 }
        // At the same load, the set with more reps is the better one. The
        // first of equals wins, so a record is the day it was first set.
        heaviest = loaded.reduce(nil as PerformedSet?) { best, set in
            guard let best else { return set }
            let (now, then) = ((set.weightKg ?? 0, set.reps ?? 0), (best.weightKg ?? 0, best.reps ?? 0))
            return now > then ? set : best
        }
        strongest = loaded.reduce(nil as PerformedSet?) { best, set in
            guard let best else { return set }
            return set.oneRepMaxKg > best.oneRepMaxKg ? set : best
        }
        estimatedOneRepMaxKg = strongest?.oneRepMaxKg
        biggest = loaded.reduce(nil as PerformedSet?) { best, set in
            guard let best else { return set }
            return set.volumeKg > best.volumeKg ? set : best
        }
        mostReps = sets.compactMap(\.reps).max()
        longestSeconds = sets.compactMap(\.seconds).max()
    }
}

nonisolated extension PerformedSet {

    // Epley, clamped where the engine clamps it: past twelve reps a set says
    // more about endurance than about a maximum, and the estimate stops being one.
    var oneRepMaxKg: Double {
        guard let load = weightKg else { return 0 }
        let counted = min(reps ?? 0, Self.epleyCeilingReps)
        return counted <= 1 ? load : load * (1 + Double(counted) / Self.epleyDivisor)
    }

    var volumeKg: Double { (weightKg ?? 0) * Double(reps ?? 0) }

    private static let epleyCeilingReps = 12
    private static let epleyDivisor = 30.0
}

nonisolated extension Array where Element == ExerciseSession {

    // One point per session for the chart: the heaviest load where there is
    // one, otherwise the most reps, otherwise the longest hold. Oldest first,
    // because that is the way a chart is read.
    var bestPerSession: [(session: ExerciseSession, best: Double)] {
        reversed().compactMap { session in
            let sets = session.sets
            let best = sets.compactMap(\.weightKg).filter { $0 > 0 }.max()
                ?? sets.compactMap(\.reps).max().map(Double.init)
                ?? sets.compactMap(\.seconds).max().map(Double.init)
            return best.map { (session, $0) }
        }
    }
}
