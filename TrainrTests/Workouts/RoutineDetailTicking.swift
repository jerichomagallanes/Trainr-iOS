@testable import Trainr

// How a movement is finished now that it has no box of its own: every set
// ticked, one after another, the way the screen does it.
extension RoutineDetailModel {

    func tickEverySet(at position: Int) {
        let sets = state.routine.exercises.first { $0.position == position }?.sets ?? []
        for set in sets where !set.isCompleted {
            var ticked = set
            ticked.isCompleted = true
            update(ticked, at: position)
        }
    }

    func untick(setNumber: Int, at position: Int) {
        guard var set = state.routine.exercises.first(where: { $0.position == position })?
            .sets.first(where: { $0.setNumber == setNumber })
        else { return }
        set.isCompleted = false
        update(set, at: position)
    }
}
