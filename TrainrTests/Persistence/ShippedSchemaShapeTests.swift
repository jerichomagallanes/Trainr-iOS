import Foundation
import SwiftData
import Testing
@testable import Trainr

// Every property a store's version is told apart by, written out as text. Two
// schemas with the same text open the same file; two that differ do not.
enum SchemaShape {
    static func of(_ versioned: any VersionedSchema.Type) -> String {
        Schema(versionedSchema: versioned).entities
            .sorted { $0.name < $1.name }
            .map { entity in
                let attributes = entity.attributes.sorted { $0.name < $1.name }.map {
                    "\($0.name):\($0.valueType)\($0.isOptional ? "?" : "")\($0.isUnique ? "!" : "")"
                }
                let relationships = entity.relationships.sorted { $0.name < $1.name }.map {
                    "\($0.name)->\($0.destination)\($0.isToOneRelationship ? "" : "[]")"
                        + "\($0.isOptional ? "?" : "")/\($0.deleteRule)/\($0.inverseName ?? "-")"
                }
                return "\(entity.name){\((attributes + relationships).joined(separator: ","))}"
            }
            .joined(separator: "\n")
    }
}

@Suite("The shape each release wrote")
struct ShippedSchemaShapeTests {

    // Read off the 2.0 build itself, before its records were changed. The
    // frozen copy of that schema has to match it property for property: the
    // version a store was written by is told from its shape, and a copy that
    // is off by one attribute is a store no released app can be migrated from.
    // One line an entity, as the shape is printed: wrapped, it could not be
    // compared with what a build prints by eye.
    // swiftlint:disable line_length
    private static let shippedInTwoPointZero = [
        "AdjustmentFeedbackRecord{answer:Optional<String>?,answeredAt:Optional<Date>?,dismissedAt:Optional<Date>?,id:UUID!,adjustment->AppliedAdjustmentRecord?/nullify/feedback}",
        "AppliedAdjustmentRecord{appliedAt:Date,id:UUID!,policyVersion:String,proposalID:String,proposalJSON:String,reason:String,undoneAt:Optional<Date>?,day->WorkoutDayRecord?/nullify/adjustments,feedback->AdjustmentFeedbackRecord?/cascade/adjustment}",
        "ExerciseSetRecord{actualOrigin:String,actualReps:Optional<Int>?,actualSeconds:Optional<Int>?,actualWeightKg:Optional<Double>?,id:UUID!,isCompleted:Bool,omittedBy:Optional<UUID>?,setNumber:Int,targetReps:Optional<Int>?,targetSeconds:Optional<Int>?,targetWeightKg:Optional<Double>?,exercise->WorkoutExerciseRecord?/nullify/sets}",
        "SessionNoteRecord{createdAt:Date,dayID:Optional<UUID>?,id:UUID!,text:String,updatedAt:Date,user->UserRecord?/nullify/notes}",
        "SessionOutcomeRecord{finishKind:String,finishedAt:Date,id:UUID!,performedSetCount:Int,plannedSetCount:Int,day->WorkoutDayRecord?/nullify/outcome}",
        "TrainingPreferenceRecord{confirmedAt:Date,id:UUID!,kind:String,minutes:Int,sourceAdjustmentID:Optional<UUID>?,updatedAt:Date,weekday:Int,user->UserRecord?/nullify/preferences}",
        "UserRecord{age:Int,availableEquipment:Array<String>,bodyUnitSystem:String,createdAt:Date,experienceLevel:String,firstName:String,fitnessGoal:String,gender:String,height:Double,id:UUID!,injuries:Array<String>,liftingUnitSystem:Optional<String>?,weight:Double,workoutDaysPerWeek:Int,workoutDuration:Int,notes->SessionNoteRecord[]/cascade/user,plans->WeeklyPlanRecord[]/cascade/user,preferences->TrainingPreferenceRecord[]/cascade/user}",
        "WeeklyPlanRecord{createdAt:Date,id:UUID!,startDate:Optional<Date>?,title:String,updatedAt:Date,weekNumber:Int,days->WorkoutDayRecord[]/cascade/plan,user->UserRecord?/nullify/plans}",
        "WorkoutDayRecord{completedAt:Optional<Date>?,dayNumber:Int,duration:Int,equipment:Array<String>,exerciseCount:Int,id:UUID!,status:String,title:String,adjustments->AppliedAdjustmentRecord[]/cascade/day,exercises->WorkoutExerciseRecord[]/cascade/day,outcome->SessionOutcomeRecord?/cascade/day,plan->WeeklyPlanRecord?/nullify/days}",
        "WorkoutExerciseRecord{addedBy:Optional<UUID>?,duration:Optional<String>?,durationMinutes:Int,equipment:Array<String>,exerciseKey:String,id:UUID!,isCompleted:Bool,measure:String,name:String,notes:String,position:Int,reps:Optional<String>?,restTime:Optional<Int>?,setCount:Optional<Int>?,videoTutorialURL:Optional<String>?,day->WorkoutDayRecord?/nullify/exercises,sets->ExerciseSetRecord[]/cascade/exercise}"
    ].joined(separator: "\n")
    // swiftlint:enable line_length

    @Test("The frozen 2.0 schema is the one 2.0 wrote")
    func theFrozenSchemaIsTheOneThatShipped() {
        #expect(SchemaShape.of(TrainrSchemaV2.self) == Self.shippedInTwoPointZero)
    }

    @Test("2.1 only adds to it: what a client shapes by hand")
    func theLiveSchemaOnlyAdds() {
        let added = Self.shippedInTwoPointZero
            .replacing(
                "WeeklyPlanRecord{createdAt:Date,id:UUID!,",
                with: "WeeklyPlanRecord{createdAt:Date,id:UUID!,origin:String,"
            )
            .replacing("notes:String,position:Int,", with: "notes:String,pinnedReps:Optional<Int>?,position:Int,")
            .replacing(
                "setCount:Optional<Int>?,videoTutorialURL",
                with: "setCount:Optional<Int>?,supersetGroup:Optional<Int>?,videoTutorialURL"
            )
            // And when a session began, for the clock that says how long it took.
            .replacing(
                "id:UUID!,status:String,title:String,adjustments->",
                with: "id:UUID!,startedAt:Optional<Date>?,status:String,title:String,adjustments->"
            )
            .replacing(
                "\nExerciseSetRecord{",
                with: "\nCustomExerciseRecord{createdAt:Date,equipment:String,exerciseKey:String!,"
                    + "measure:String,name:String,primaryMuscle:String,retiredAt:Optional<Date>?}"
                    + "\nExerciseSetRecord{"
            )
        #expect(SchemaShape.of(TrainrSchemaV3.self) == added)
    }
}
