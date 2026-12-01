import Foundation

// A movement as the client describes it: what it is called, what it needs,
// what it trains and how a set of it is counted. Four answers, because those
// are the four the app cannot work without and the only four it can use.
nonisolated struct OwnExerciseForm: Equatable, Sendable {
    var name = ""
    var equipment: Equipment?
    var primary: MuscleGroup?
    var measure: ExerciseMeasure?

    static let maxNameCharacters = 40

    var cleanName: String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    var isComplete: Bool {
        !cleanName.isEmpty && equipment != nil && primary != nil && measure != nil
    }

    func named(_ name: String) -> OwnExerciseForm {
        var copy = self
        copy.name = String(name.prefix(Self.maxNameCharacters))
        return copy
    }

    // The four answers one of theirs was made with, to be changed.
    static func of(_ entry: CatalogExercise) -> OwnExerciseForm {
        OwnExerciseForm(
            name: entry.name, equipment: entry.equipment, primary: entry.primary, measure: entry.measure
        )
    }
}

nonisolated extension ExerciseCatalog {
    // Two movements with one name cannot be told apart in a list, whoever
    // wrote either of them. A movement being renamed does not stand in its
    // own way.
    func nameIsTaken(_ name: String, except key: String? = nil) -> Bool {
        let wanted = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard !wanted.isEmpty else { return false }
        return (all + own).contains { $0.key != key && $0.name.lowercased() == wanted }
    }
}

// One stored movement of the client's own, as plain values.
nonisolated struct OwnExerciseRow: Equatable, Sendable {
    var key: String
    var name: String
    var equipment: String
    var primaryMuscle: String
    var measure: String
    var isRetired = false
}

nonisolated enum OwnExercises {
    static let keyPrefix = "own_"

    static func newKey() -> String {
        keyPrefix + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    // The pattern is the one thing nobody was asked. Isolation is the answer
    // that claims least: it gives the movement the shorter rest and the higher
    // reps, and never counts it as one of the lifts a week is built around.
    static func entry(
        key: String, name: String, equipment: Equipment, primary: MuscleGroup, measure: ExerciseMeasure
    ) -> CatalogExercise {
        CatalogExercise(
            key: key, name: name, primary: primary, secondary: [], equipment: equipment,
            measure: measure, pattern: .isolation, staple: false, summary: "", steps: [],
            isOwn: true
        )
    }

    // A row this build cannot read is a movement it cannot describe, and is
    // left out rather than guessed at.
    static func entry(_ row: OwnExerciseRow) -> CatalogExercise? {
        guard let equipment = Equipment(rawValue: row.equipment),
              let primary = MuscleGroup(rawValue: row.primaryMuscle),
              let measure = ExerciseMeasure(rawValue: row.measure)
        else { return nil }
        return entry(key: row.key, name: row.name, equipment: equipment, primary: primary, measure: measure)
    }
}

// The shipped catalog with the client's own movements beside it. A catalog is
// read where nothing can wait for storage, so theirs are held in memory: read
// once, at launch, and replaced whenever one is written.
nonisolated final class OwnExerciseShelf: ExerciseCatalog, @unchecked Sendable {

    private let shipped: any ExerciseCatalog
    private let lock = NSLock()
    private var listed: [CatalogExercise] = []
    private var byKey: [String: CatalogExercise] = [:]

    init(shipped: any ExerciseCatalog, rows: [OwnExerciseRow] = []) {
        self.shipped = shipped
        replace(rows)
    }

    func replace(_ rows: [OwnExerciseRow]) {
        let entries = rows.compactMap { row in OwnExercises.entry(row).map { (row, $0) } }
        let known = Dictionary(entries.map { ($0.1.key, $0.1) }, uniquingKeysWith: { first, _ in first })
        let offered = entries.filter { !$0.0.isRetired }.map(\.1)
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
        lock.withLock {
            byKey = known
            listed = offered
        }
    }

    var all: [CatalogExercise] { shipped.all }

    var own: [CatalogExercise] { lock.withLock { listed } }

    subscript(key: String) -> CatalogExercise? {
        shipped[key] ?? lock.withLock { byKey[key] }
    }
}

// Writes a movement of the client's own to storage and puts it on the shelf.
final class OwnExerciseRepository {

    private let store: TrainingStore
    private let shelf: OwnExerciseShelf
    private let newKey: () -> String
    private let now: () -> Date

    init(
        store: TrainingStore,
        shelf: OwnExerciseShelf,
        newKey: @escaping () -> String = OwnExercises.newKey,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.shelf = shelf
        self.newKey = newKey
        self.now = now
    }

    // Nil when the form is incomplete or the name is taken.
    func create(_ form: OwnExerciseForm) throws -> CatalogExercise? {
        guard form.isComplete, let equipment = form.equipment, let primary = form.primary,
              let measure = form.measure, !shelf.nameIsTaken(form.cleanName)
        else { return nil }
        let entry = OwnExercises.entry(
            key: newKey(), name: form.cleanName, equipment: equipment, primary: primary, measure: measure
        )
        try store.insertOwnExercise(
            OwnExerciseRow(
                key: entry.key, name: entry.name, equipment: equipment.rawValue,
                primaryMuscle: primary.rawValue, measure: measure.rawValue
            ),
            createdAt: now()
        )
        shelf.replace(try store.ownExercises())
        return entry
    }

    // One of theirs, changed. Its key stays, so every workout and every set
    // logged with it are still its own, and a new name reaches all of them.
    // Nil when the form is incomplete, the name is another movement's, the
    // movement is not one of theirs still on the list, or how a set of it is
    // counted would change while a workout has it.
    func update(key: String, form: OwnExerciseForm) throws -> CatalogExercise? {
        guard let current = shelf.own.first(where: { $0.key == key }),
              form.isComplete, let equipment = form.equipment, let primary = form.primary,
              let measure = form.measure, !shelf.nameIsTaken(form.cleanName, except: key)
        else { return nil }
        if measure != current.measure, try isInWorkouts(key: key) { return nil }
        let written = try store.updateOwnExercise(
            OwnExerciseRow(
                key: key, name: form.cleanName, equipment: equipment.rawValue,
                primaryMuscle: primary.rawValue, measure: measure.rawValue
            )
        )
        shelf.replace(try store.ownExercises())
        guard written else { return nil }
        return OwnExercises.entry(
            key: key, name: form.cleanName, equipment: equipment, primary: primary, measure: measure
        )
    }

    // Whether any workout, in any week, has it. Once one does, how a set of it
    // is counted stays: the sets already written, and anything logged, are in
    // that shape.
    func isInWorkouts(key: String) throws -> Bool {
        try store.workoutsUse(exerciseKey: key)
    }

    func delete(key: String) throws {
        try store.retireOwnExercise(key: key, at: now())
        shelf.replace(try store.ownExercises())
    }
}
