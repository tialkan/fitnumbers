//
//  CatalogExercise.swift
//  fit numbers
//
//  Read-only catalog record. `id` is the permanent integer form of the source
//  "HRK-0001" code and is what program share-codes reference.
//
//  Names only. The catalogue carries no muscle, equipment or source data —
//  see FIT_NUMBERS_DB.md for why — so this type is a name and the aliases that
//  find it, and nothing else.
//

import Foundation

struct CatalogExercise: Identifiable, Hashable, Sendable {
    let id: Int                 // 1...2473  (HRK-0001 -> 1)
    let code: String            // "HRK-0001"
    let name: String            // "Barbell Bench Press"
    /// Other things people type to find this: short forms, abbreviations and
    /// Turkish names. Searched, never displayed as the exercise's own name.
    let altNames: [String]
}
