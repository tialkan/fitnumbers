//
//  Taxonomy.swift
//  fit numbers
//
//  The muscle-region, equipment-class and environment facets lived here. They
//  described catalogue data the app no longer ships — FitNumbersDB carries
//  names and search aliases only — so they went with it. What remains is the
//  one taxonomy the app owns itself: how a user groups exercises in a block.
//

import Foundation

/// How exercises are grouped inside a program block.
enum GroupType: Int, Codable, CaseIterable, Identifiable {
    case none = 0
    case superset = 1
    case circuit = 2
    case dropset = 3

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .none: return "None"
        case .superset: return "Superset"
        case .circuit: return "Circuit"
        case .dropset: return "Drop set"
        }
    }
}
