import Foundation
import SwiftData

@Observable
final class AppDependencies {

    let store: TrainingStore
    let planGenerator: any PlanGenerator
    let breadcrumbs: any Breadcrumbs
    let catalog: any ExerciseCatalog
    // The movements the client made themselves: written here, read through
    // the catalog like any other.
    let ownExercises: OwnExerciseRepository
    let interpreter: any IntentInterpreter
    let modelInstaller: any LocalModelInstaller
    // The only path allowed to change today's plan, and it shares the store's
    // container so both read the one open database.
    let adjustments: AdjustmentStore
    // What says a countdown is over on the lock screen. Silent unless the
    // running app asks for the real one: no test or preview should reach the
    // system.
    let timerAlerts: any TimerAlerts

    init(
        store: TrainingStore,
        planGenerator: any PlanGenerator,
        breadcrumbs: any Breadcrumbs,
        catalog: any ExerciseCatalog = BundleExerciseCatalog(),
        interpreter: any IntentInterpreter = UnavailableInterpreter(),
        modelInstaller: any LocalModelInstaller = UnavailableModelInstaller(),
        timerAlerts: any TimerAlerts = SilentTimerAlerts()
    ) {
        self.store = store
        self.timerAlerts = timerAlerts
        self.planGenerator = planGenerator
        self.breadcrumbs = breadcrumbs
        // Whatever catalog is handed in, the client's own movements sit beside
        // it, so every screen that asks what a movement is gets an answer.
        let shelf = (catalog as? OwnExerciseShelf)
            ?? OwnExerciseShelf(shipped: catalog, rows: (try? store.ownExercises()) ?? [])
        self.catalog = shelf
        self.ownExercises = OwnExerciseRepository(store: store, shelf: shelf)
        self.interpreter = interpreter
        self.modelInstaller = modelInstaller
        self.adjustments = AdjustmentStore(container: store.container, catalog: shelf)
    }

    // Reported with the action's name and never its subject.
    @discardableResult
    func attempt<T>(_ action: String, _ work: () throws -> T) -> T? {
        do {
            return try work()
        } catch {
            breadcrumbs.report(error, doing: action)
            return nil
        }
    }

    func attempt<T>(_ action: String, _ work: () throws -> T?) -> T? {
        do {
            return try work()
        } catch {
            breadcrumbs.report(error, doing: action)
            return nil
        }
    }

    static func openTrainingStore(_ breadcrumbs: any Breadcrumbs) throws -> ModelContainer {
        try TrainingStore.container(inMemory: startsFresh, breadcrumbs: breadcrumbs)
    }

    // Nothing, when the training data will not open. There is deliberately no
    // in-memory stand-in: an upgrade is when that open is most likely to fail,
    // and a week trained into a store that dies with the process is worse than
    // a session the app refuses to start.
    static func live(
        breadcrumbs: any Breadcrumbs = CrashlyticsBreadcrumbs(),
        open: @MainActor (any Breadcrumbs) throws -> ModelContainer = openTrainingStore
    ) -> AppDependencies? {
        let container: ModelContainer
        do {
            container = try open(breadcrumbs)
        } catch {
            breadcrumbs.report(error, doing: "openTrainingStore")
            return nil
        }
        let store = TrainingStore(container: container)
        #if DEBUG
        UITestFixtures.seedIfRequested(into: store)
        #endif
        let installer = makeModelInstaller()
        let engine = LlamaEngine(modelFile: { installer.readyFile })
        // One shelf for the app and the generator: next week's numbers for a
        // movement of the client's own are worked out from the same entry the
        // editor shows.
        let shelf = OwnExerciseShelf(
            shipped: BundleExerciseCatalog(), rows: (try? store.ownExercises()) ?? []
        )
        return AppDependencies(
            store: store,
            planGenerator: makePlanGenerator(catalog: shelf),
            breadcrumbs: breadcrumbs,
            catalog: shelf,
            interpreter: LlamaIntentInterpreter(installer: installer, eligibility: .current, model: engine),
            modelInstaller: installer,
            // A launch on a throwaway store is a test, and a system prompt over
            // the screen under test would stop every tap after it. The one
            // test that is about the notification asks for the real thing.
            timerAlerts: startsFresh && !asksForRealAlerts ? SilentTimerAlerts() : SystemTimerAlerts()
        )
    }

    static var preview: AppDependencies {
        // swiftlint:disable:next force_try
        let store = TrainingStore(container: try! TrainingStore.container(inMemory: true))
        return AppDependencies(
            store: store, planGenerator: WeekPlanGenerator(), breadcrumbs: NoBreadcrumbs()
        )
    }

    private static var asksForRealAlerts: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-systemTimerAlerts")
        #else
        false
        #endif
    }

    private static var startsFresh: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-inMemoryStore")
        #else
        false
        #endif
    }

    // Last week's movements carried forward wherever nothing forces a change,
    // and a week built from the catalog otherwise.
    private static func makePlanGenerator(catalog: any ExerciseCatalog) -> any PlanGenerator {
        #if DEBUG
        if let failing = UITestFixtures.failingGeneratorIfRequested() { return failing }
        if let slow = UITestFixtures.slowGeneratorIfRequested() { return slow }
        #endif
        return WeekPlanGenerator(catalog: catalog)
    }

    private static func makeModelInstaller() -> any LocalModelInstaller {
        #if DEBUG
        if let fake = UITestFixtures.fakeModelInstallerIfRequested() { return fake }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(filePath: NSHomeDirectory()).appending(path: "Library/Application Support")
        let configuration = URLSessionConfiguration.background(withIdentifier: "com.jericx.trainr.model")
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = false
        return ModelInstaller(
            directory: support.appending(path: "models"),
            eligibility: .current,
            configuration: configuration,
            freeSpace: { _ in
                let home = URL(filePath: NSHomeDirectory())
                let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                return values?.volumeAvailableCapacityForImportantUsage ?? 0
            }
        )
    }
}
