import Foundation
import Testing
@testable import Trainr

@MainActor
@Suite("A movement the client made themselves")
struct OwnExerciseTests {

    private let dependencies: AppDependencies
    private var catalog: any ExerciseCatalog { dependencies.catalog }
    private var made = 0

    init() throws {
        let store = TrainingStore(container: try TrainingStore.container(inMemory: true))
        dependencies = AppDependencies(
            store: store, planGenerator: WeekPlanGenerator(), breadcrumbs: NoBreadcrumbs()
        )
    }

    private let landmine = OwnExerciseForm(
        name: "  Landmine   twist ", equipment: .barbell, primary: .abdominals, measure: .weightAndReps
    )

    @Test("It is listed as theirs and known by its key")
    func itIsListedAndKnown() throws {
        let made = try #require(try dependencies.ownExercises.create(landmine))

        #expect(made.name == "Landmine twist")
        #expect(made.isOwn)
        #expect(made.key.hasPrefix(OwnExercises.keyPrefix))
        #expect(catalog.own.map(\.key) == [made.key])
        #expect(catalog[made.key]?.primary == .abdominals)
        #expect(catalog[made.key]?.role == .isolation)
    }

    // A written week and a substitute are drawn from what ships, so nothing
    // the client made can turn up in a workout they did not put it in.
    @Test("What ships with the app is never joined by what the client made")
    func whatShipsStaysWhatShips() throws {
        let shipped = catalog.all.count
        _ = try dependencies.ownExercises.create(landmine)

        #expect(catalog.all.count == shipped)
        #expect(catalog.all.allSatisfy { !$0.isOwn })
        #expect(catalog["barbell_squat"]?.isOwn == false)
    }

    @Test("Two movements cannot share a name")
    func namesAreNotShared() throws {
        _ = try dependencies.ownExercises.create(landmine)
        var again = landmine
        again.name = "LANDMINE TWIST"
        var shippedName = landmine
        shippedName.name = try #require(catalog["barbell_squat"]).name

        #expect(try dependencies.ownExercises.create(again) == nil)
        #expect(try dependencies.ownExercises.create(shippedName) == nil)
        #expect(catalog.own.count == 1)
    }

    @Test("An unfinished form makes nothing")
    func anUnfinishedFormMakesNothing() throws {
        var blank = landmine
        blank.name = "   "
        var noKit = landmine
        noKit.equipment = nil
        var noMuscle = landmine
        noMuscle.primary = nil
        var noMeasure = landmine
        noMeasure.measure = nil

        for form in [blank, noKit, noMuscle, noMeasure] {
            #expect(try dependencies.ownExercises.create(form) == nil)
        }
        #expect(try dependencies.store.ownExercises().isEmpty)
    }

    // A week that still holds it has to go on knowing what it is.
    @Test("A deleted movement leaves the list but is still known")
    func deletedButKnown() throws {
        let made = try #require(try dependencies.ownExercises.create(landmine))

        try dependencies.ownExercises.delete(key: made.key)

        #expect(catalog.own.isEmpty)
        #expect(catalog[made.key]?.name == "Landmine twist")
    }

    @Test("What was stored is read back by an app that has never seen it")
    func itIsReadBackAtLaunch() throws {
        let made = try #require(try dependencies.ownExercises.create(landmine))

        let relaunched = AppDependencies(
            store: dependencies.store, planGenerator: WeekPlanGenerator(), breadcrumbs: NoBreadcrumbs()
        )

        #expect(relaunched.catalog.own.map(\.key) == [made.key])
    }

    // The file is allowed to hold what this build does not understand.
    @Test("A row this build cannot read is left out")
    func anUnreadableRowIsLeftOut() {
        let shelf = OwnExerciseShelf(shipped: testCatalog, rows: [
            OwnExerciseRow(
                key: "own_x", name: "Mystery", equipment: "trampoline",
                primaryMuscle: "CHEST", measure: "REPS"
            )
        ])

        #expect(shelf.own.isEmpty)
        #expect(shelf["own_x"] == nil)
    }

    @Test("It is found and filtered like everything else, and never suggested")
    func foundFilteredNeverSuggested() throws {
        let made = try #require(try dependencies.ownExercises.create(landmine))
        let library = ExerciseLibrary(catalog: catalog)

        #expect(library.matching().count == catalog.all.count + 1)
        #expect(library.matching("landmine twist").map(\.key).contains(made.key))
        #expect(library.matching(muscles: [.abdominals]).map(\.key).contains(made.key))
        #expect(!library.matching(equipment: [.dumbbell]).map(\.key).contains(made.key))
        #expect(!library.alternatives(
            to: "plank", owned: Set(Equipment.allCases), injuries: [], taken: []
        ).map(\.key).contains(made.key))
    }

    // Nothing is known about it that a starting weight could be worked out
    // from, so none is invented: the reps are offered and the weight is theirs.
    @Test("It arrives in a workout with reps and no guessed weight")
    func noGuessedWeight() throws {
        let made = try #require(try dependencies.ownExercises.create(landmine))

        let added = try #require(ExercisePrefill(catalog: catalog).exercise(
            for: made.key, user: testUser(), history: [], now: Date()
        ))

        #expect(added.name == "Landmine twist")
        #expect(added.sets.count == 3)
        #expect(added.sets.allSatisfy { ($0.targetReps ?? 0) >= 1 && $0.targetWeightKg == nil })
        #expect(WorkoutDraft(dayNumber: 1).adding([added]).canBeSaved)
    }

    // MARK: - The form

    @Test("The form opens on the name that was being searched for")
    func theFormTakesTheSearch() {
        #expect(OwnExerciseModel(dependencies: dependencies, name: "landmine twist").state.form.name
            == "landmine twist")
    }

    @Test("It can be saved once all four questions are answered")
    func fourAnswers() {
        let model = OwnExerciseModel(dependencies: dependencies, name: "Landmine twist")
        #expect(!model.state.canBeSaved)

        model.equipment(.barbell)
        model.muscle(.abdominals)
        #expect(!model.state.canBeSaved)
        model.measure(.weightAndReps)

        #expect(model.state.canBeSaved)
        #expect(model.save() != nil)
        #expect(catalog.own.map(\.name) == ["Landmine twist"])
    }

    @Test("A name another movement already has is said and cannot be saved")
    func aTakenNameIsSaid() throws {
        let model = OwnExerciseModel(dependencies: dependencies)
        model.equipment(.barbell)
        model.muscle(.quadriceps)
        model.measure(.weightAndReps)

        model.name(try #require(catalog["barbell_squat"]).name.uppercased())

        #expect(model.state.nameIsTaken)
        #expect(!model.state.canBeSaved)
        #expect(model.save() == nil)
        #expect(catalog.own.isEmpty)
    }

    @Test("A name stops at its limit")
    func aNameStops() {
        let model = OwnExerciseModel(dependencies: dependencies)

        model.name(String(repeating: "x", count: 200))

        #expect(model.state.form.name.count == OwnExerciseForm.maxNameCharacters)
    }

    // MARK: - The picker

    private func picker(replacing: String? = nil) -> ExercisePickerModel {
        ExercisePickerModel(
            dependencies: dependencies, userID: nil, owned: [], injuries: [],
            inWorkout: [], replacing: replacing, room: 5
        )
    }

    @Test("What the client made has its own place above the list")
    func yoursHasItsPlace() throws {
        let made = try #require(try dependencies.ownExercises.create(landmine))

        let state = picker().state

        #expect(state.yours.map(\.key) == [made.key])
        #expect(state.yours.first?.isOwn == true)
        #expect(state.results.count == catalog.all.count + 1)
    }

    // They made it to use it, and what they had ticked is still ticked.
    @Test("A movement just made arrives ticked")
    func justMadeIsTicked() throws {
        let picker = picker()
        picker.toggle("push_up")

        let made = try #require(try dependencies.ownExercises.create(landmine))
        picker.created(made.key)

        #expect(picker.state.selected == ["push_up", made.key])
        #expect(picker.state.yours.first?.isSelected == true)
    }

    @Test("A deleted movement is no longer ticked")
    func deletedIsNotTicked() throws {
        let made = try #require(try dependencies.ownExercises.create(landmine))
        let picker = picker()
        picker.toggle(made.key)

        try dependencies.ownExercises.delete(key: made.key)
        picker.refresh()

        #expect(picker.state.selected.isEmpty)
        #expect(picker.state.yours.isEmpty)
    }

    // MARK: - Its own page

    @Test("Its page says it is theirs, and deleting it takes it off the list")
    func itsPageDeletes() throws {
        let made = try #require(try dependencies.ownExercises.create(landmine))
        let page = ExerciseDetailModel(dependencies: dependencies, exerciseKey: made.key)

        #expect(page.state.isOwn)
        #expect(page.state.steps.isEmpty)
        #expect(page.delete())
        #expect(catalog.own.isEmpty)
    }

    @Test("A movement that ships with the app cannot be deleted")
    func shippedCannotBeDeleted() {
        let page = ExerciseDetailModel(dependencies: dependencies, exerciseKey: "barbell_squat")

        #expect(!page.state.isOwn)
        #expect(!page.delete())
    }
}
