//
//  Taxonomy.swift
//  fit numbers
//
//  Canonical English filter facets. Each rawValue matches the exact string
//  stored in catalog.sqlite so filtering maps directly to SQL predicates.
//

import Foundation

/// Primary muscle region — main "muscle group" filter facet.
enum MuscleRegion: String, CaseIterable, Identifiable, Codable {
    case chest = "Chest"
    case back = "Back"
    case shoulders = "Shoulders"
    case upperArms = "Upper arms"
    case forearms = "Forearms"
    case upperLegs = "Upper legs"
    case lowerLegs = "Lower legs"
    case core = "Core & lower back"
    case cardioFullBody = "Cardio / full body"
    case neck = "Neck"
    case unspecified = "Unspecified"

    var id: String { rawValue }
    var label: String { rawValue }

    /// Facets shown as filter chips (Unspecified is hidden from the picker).
    static var filterable: [MuscleRegion] { allCases.filter { $0 != .unspecified } }
}

/// Equipment class — coarse equipment filter facet (granular equipment is shown
/// only on the detail screen).
enum EquipmentClass: String, CaseIterable, Identifiable, Codable {
    case freeWeights = "Free weights"
    case machineCable = "Machine / cable"
    case bodyweight = "Bodyweight"
    case portable = "Portable / accessory"
    case cardio = "Cardio machine"
    case specialty = "Specialty / strongman"

    var id: String { rawValue }
    var label: String { rawValue }
}

/// Training environment — home/gym filter facet. Stored per-exercise as a
/// pipe-separated multi-value, so matching uses substring containment.
enum TrainingEnvironment: String, CaseIterable, Identifiable, Codable {
    case homeNoEquip = "Home (no equipment)"
    case homeEquip = "Home (with equipment)"
    case gym = "Usually gym"
    case depends = "Depends on equipment/space"
    case specialGym = "Special area / gym"

    var id: String { rawValue }
    var label: String { rawValue }
}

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
