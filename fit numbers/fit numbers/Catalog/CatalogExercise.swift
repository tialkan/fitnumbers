//
//  CatalogExercise.swift
//  fit numbers
//
//  Read-only catalog record. `id` is the permanent integer form of the source
//  "HRK-0001" code and is what program share-codes reference.
//

import Foundation

struct CatalogExercise: Identifiable, Hashable, Sendable {
    let id: Int                 // 1...2225  (HRK-0001 -> 1)
    let code: String            // "HRK-0001"
    let name: String            // "Barbell Bench Press"
    let altNames: [String]
    let category: String        // "Strength", ...
    let region: MuscleRegion
    let equipmentClass: EquipmentClass
    let primaryMuscles: [String]
    let secondaryMuscles: [String]
    let equipment: [String]
    let environments: [TrainingEnvironment]
    let family: String
    let attribution: String

    /// Convenience: does this exercise require no equipment at all?
    var isBodyweight: Bool { equipmentClass == .bodyweight }
}
