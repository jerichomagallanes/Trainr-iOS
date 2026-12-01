import Foundation
import Testing
@testable import Trainr

// One of the client's own, changed after it was made. Its key stays, so every
// workout and every set logged with it are still its own; a new name reaches
// all of them; and once a workout has it, how a set of it is counted stays.
@MainActor
@Suite("Changing a movement the client made")
struct OwnExerciseEditingTests {

    private let dependencies: AppDependencies
    private var store: TrainingStore { dependencies.store }
    private var catalog: any ExerciseCatalog { dependencies.catalog }
    private var repository: OwnExerciseRepository { dependencies.ownExercises }
    private let user = UserProfile(
        firstName: "Jericho", age: 30, gender: .male, weight: 80, fitnessGoal: .muscleGain,
        experienceLevel: .intermediate, availableEquipment: [.dumbbell, .barbell],
        workoutDaysPerWeek: 3, workoutDuration: 40
    )

    init() throws {
        let store = TrainingStore(container: try TrainingStore.container(inMemory: true))
        dependencies = AppDependencies(
            store: store, planGenerator: WeekPlanGenerator(), breadcrumbs: NoBreadcrumbs()
        )
    }

    private let sandbag = OwnExerciseForm(
        name: "Sandbag toss", equipment: .other, primary: .glutes, measure: .reps
    )

    private func made(_ form: OwnExerciseForm? = nil) throws -> CatalogExercise {
        try #require(try repository.create(form ?? sandbag))
    }

    private func with(
        _ form: OwnExerciseForm, name: String? = nil, equipment: Equipment? = nil,
        primary: MuscleGroup? = nil, measure: ExerciseMeasure? = nil
    ) -> OwnExerciseForm {
        var changed = form
        if let name { changed.name = name }
        if let equipment { changed.equipment = equipment }
        if let primary { changed.primary = primary }
        if let measure { changed.measure = measure }
        return changed
    }

    // The sample week dated from today with the movement added to its last
    // day, saved: a workout that has it.
    @discardableResult
    private func putInAWorkout(_ entry: CatalogExercise) throws -> WorkoutDay {
        try store.saveUser(user)
        var plan = SampleWorkoutData.weekOne
        plan.userID = user.id
        plan.startDate = WorkoutWeek.startOfDay()
        plan.workoutDays = plan.workoutDays.map { day in
            var fresh = day.unlogged()
            fresh.id = day.id
            return fresh
        }
        try store.savePlan(plan)
        let stored = try #require(try store.plan(for: user.id, weekNumber: 1))
        let day = try #require(stored.workoutDays.last)
        let added = try #require(ExercisePrefill(catalog: catalog).exercise(
            for: entry.key, user: user, history: [], now: .now
        ))
        try store.saveEditedDay(
            WorkoutDraft(day).adding([added]).day(from: day, fallbackTitle: "Workout")
                .described(for: user, catalog: catalog),
            planID: stored.id
        )
        return try #require(try store.day(id: day.id))
    }

    // MARK: - What is stored

    @Test("A changed movement keeps its key and is listed as it now is")
    func itKeepsItsKey() throws {
        let entry = try made()

        let changed = try repository.update(
            key: entry.key, form: with(sandbag, name: "Sandbag throw", equipment: .kettlebell, primary: .lats)
        )

        #expect(changed?.key == entry.key)
        #expect(catalog.own.map(\.name) == ["Sandbag throw"])
        #expect(catalog[entry.key]?.equipment == .kettlebell)
        #expect(catalog[entry.key]?.primary == .lats)
        #expect(try store.ownExercises().first?.name == "Sandbag throw")
    }

    // It is the same movement, so every workout that has it, logged or not,
    // takes the name the client now gives it.
    @Test("A new name reaches every workout that has it")
    func aRenameReachesTheWorkouts() throws {
        let entry = try made()
        let day = try putInAWorkout(entry)

        _ = try repository.update(key: entry.key, form: with(sandbag, name: "  Sandbag   throw "))

        let stored = try #require(try store.day(id: day.id))
        #expect(stored.exercises.contains { $0.exerciseKey == entry.key && $0.name == "Sandbag throw" })
        #expect(!stored.exercises.contains { $0.name == "Sandbag toss" })
    }

    @Test("Its own name does not stand in its way, but another movement's does")
    func onlyAnotherNameIsTaken() throws {
        let entry = try made()
        _ = try made(with(sandbag, name: "Towel row"))
        let shipped = try #require(catalog["barbell_squat"]).name

        let sameName = try repository.update(key: entry.key, form: with(sandbag, name: "SANDBAG TOSS"))
        #expect(sameName?.name == "SANDBAG TOSS")
        #expect(try repository.update(key: entry.key, form: with(sandbag, name: "Towel row")) == nil)
        #expect(try repository.update(key: entry.key, form: with(sandbag, name: shipped)) == nil)
        #expect(catalog[entry.key]?.name == "SANDBAG TOSS")
    }

    // The sets already written, and anything logged, are in the shape it was
    // made with, so that answer stays once a workout has it.
    @Test("How a set is counted can change only while no workout has it")
    func theMeasureStaysOnceInAWorkout() throws {
        let entry = try made()
        #expect(try !repository.isInWorkouts(key: entry.key))
        #expect(try repository.update(key: entry.key, form: with(sandbag, measure: .duration))?.measure == .duration)

        try putInAWorkout(try #require(catalog[entry.key]))

        #expect(try repository.isInWorkouts(key: entry.key))
        #expect(try repository.update(key: entry.key, form: with(sandbag, measure: .reps)) == nil)
        #expect(catalog[entry.key]?.measure == .duration)
        let renamed = try repository.update(
            key: entry.key, form: with(sandbag, name: "Sandbag carry", measure: .duration)
        )
        #expect(renamed != nil)
    }

    @Test("A deleted movement, or an unfinished form, changes nothing")
    func deletedOrUnfinishedChangesNothing() throws {
        let entry = try made()

        var unfinished = sandbag
        unfinished.equipment = nil
        #expect(try repository.update(key: entry.key, form: unfinished) == nil)
        #expect(try repository.update(key: "barbell_squat", form: sandbag) == nil)
        try repository.delete(key: entry.key)
        #expect(try repository.update(key: entry.key, form: with(sandbag, name: "Sandbag throw")) == nil)
        #expect(catalog[entry.key]?.name == "Sandbag toss")
    }

    // MARK: - The form

    @Test("Changing one of theirs opens on its four answers")
    func theFormOpensOnItsAnswers() throws {
        let entry = try made()

        let model = OwnExerciseModel(dependencies: dependencies, editing: entry.key)

        #expect(model.state.isEditing)
        #expect(model.state.form == OwnExerciseForm(
            name: "Sandbag toss", equipment: .other, primary: .glutes, measure: .reps
        ))
        #expect(!model.state.nameIsTaken)
        #expect(model.state.canBeSaved)
    }

    @Test("While no workout has it, how a set is counted can change, and saving writes it")
    func theFormChangesAndSaves() throws {
        let entry = try made()
        let model = OwnExerciseModel(dependencies: dependencies, editing: entry.key)

        model.name("Sandbag throw")
        model.measure(.duration)
        #expect(!model.state.measureIsLocked)

        #expect(model.save() == entry.key)
        #expect(catalog[entry.key]?.name == "Sandbag throw")
        #expect(catalog[entry.key]?.measure == .duration)
    }

    @Test("Once a workout has it, how a set is counted is held")
    func theFormHoldsTheMeasure() throws {
        let entry = try made()
        try putInAWorkout(entry)
        let model = OwnExerciseModel(dependencies: dependencies, editing: entry.key)

        model.measure(.duration)

        #expect(model.state.measureIsLocked)
        #expect(model.state.form.measure == .reps)
    }

    // MARK: - Its page

    @Test("Its page can change it while it is on the list, and reads it again after")
    func itsPageChangesAndReloads() throws {
        let entry = try made()
        let page = ExerciseDetailModel(dependencies: dependencies, exerciseKey: entry.key)
        #expect(page.state.canChange)

        _ = try repository.update(key: entry.key, form: with(sandbag, name: "Sandbag throw"))
        page.reload()

        #expect(page.state.name == "Sandbag throw")
    }

    @Test("Deleted, its page has nothing left to change")
    func aDeletedOneHasNothingToChange() throws {
        let entry = try made()
        try repository.delete(key: entry.key)

        let page = ExerciseDetailModel(dependencies: dependencies, exerciseKey: entry.key)

        #expect(page.state.isOwn)
        #expect(!page.state.canChange)
        #expect(!page.delete())
    }

    // MARK: - A workout open in the editor

    @Test("A renamed movement takes its new name in the editor without counting as a change")
    func theEditorTakesTheNewName() throws {
        let entry = try made()
        let day = try putInAWorkout(entry)
        let editor = WorkoutEditorModel(
            dependencies: dependencies, target: EditTarget(dayID: day.id, dayNumber: day.dayNumber)
        )
        editor.load()

        _ = try repository.update(key: entry.key, form: with(sandbag, name: "Sandbag throw"))
        editor.ownExerciseChanged(entry.key)

        let names = editor.state.draft.exercises.map(\.exercise.name)
        #expect(names.contains("Sandbag throw"))
        #expect(!names.contains("Sandbag toss"))
        #expect(!editor.state.hasChanges)
    }

    // One this edit has just added, counted another way, is made again the
    // way adding it would make it, as many sets as it had.
    @Test("One just added and counted another way is made again with its sets")
    func aJustAddedOneIsMadeAgain() throws {
        let entry = try made()
        let day = try putInAWorkout(try made(with(sandbag, name: "Towel row")))
        let editor = WorkoutEditorModel(
            dependencies: dependencies, target: EditTarget(dayID: day.id, dayNumber: day.dayNumber)
        )
        editor.load()
        editor.add([entry.key])
        let added = try #require(editor.state.draft.exercises.first { $0.exercise.exerciseKey == entry.key })
        editor.addSet(to: added.id)

        _ = try repository.update(key: entry.key, form: with(sandbag, measure: .duration))
        editor.ownExerciseChanged(entry.key)

        let timed = try #require(editor.state.draft.exercises.first { $0.exercise.exerciseKey == entry.key })
        #expect(timed.id == added.id)
        #expect(timed.exercise.measure == .duration)
        #expect(timed.exercise.sets.count == added.exercise.sets.count + 1)
        #expect(timed.exercise.sets.allSatisfy { $0.targetReps == nil })
    }
}
