//
//  ProgramModels.swift
//  fit numbers
//
//  SwiftData models for user-created programs. A Program is an ordered list of
//  Blocks (days/sections); each Block is an ordered list of ProgrammedExercises
//  that reference the catalog by permanent id.
//

import Foundation
import SwiftData

/// Lifting tempo, four phases (eccentric-pauseBottom-concentric-pauseTop).
struct Tempo: Codable, Hashable {
    var eccentric: Int
    var pauseBottom: Int
    var concentric: Int
    var pauseTop: Int

    var display: String { "\(eccentric)-\(pauseBottom)-\(concentric)-\(pauseTop)" }
    static let standard = Tempo(eccentric: 2, pauseBottom: 0, concentric: 1, pauseTop: 0)
}

@Model
final class Program {
    var name: String
    var createdAt: Date
    var updatedAt: Date
    @Relationship(deleteRule: .cascade, inverse: \Block.program)
    var blocks: [Block]

    init(name: String) {
        self.name = name
        self.createdAt = .now
        self.updatedAt = .now
        self.blocks = []
    }

    var orderedBlocks: [Block] { blocks.sorted { $0.order < $1.order } }
}

@Model
final class Block {
    var order: Int
    var label: String?
    var weekday: Int?          // 0 = Monday ... 6 = Sunday; nil = cycle/unassigned
    var program: Program?
    @Relationship(deleteRule: .cascade, inverse: \ProgrammedExercise.block)
    var items: [ProgrammedExercise]

    init(order: Int, label: String? = nil, weekday: Int? = nil) {
        self.order = order
        self.label = label
        self.weekday = weekday
        self.items = []
    }

    var orderedItems: [ProgrammedExercise] { items.sorted { $0.order < $1.order } }

    var displayTitle: String {
        if let label, !label.isEmpty { return label }
        return "Block \(order + 1)"
    }
}

@Model
final class ProgrammedExercise {
    var order: Int
    var catalogExerciseId: Int
    var groupId: Int?
    var groupType: GroupType
    // Prescription (all optional):
    var sets: Int?
    var repsLow: Int?
    var repsHigh: Int?
    var restSec: Int?
    var rpeTimes10: Int?
    var tempo: Tempo?
    var note: String?          // local only — never included in a share code
    var block: Block?

    init(order: Int, catalogExerciseId: Int) {
        self.order = order
        self.catalogExerciseId = catalogExerciseId
        self.groupType = .none
    }

    /// Compact human summary, e.g. "4 × 8–10 · 90s · RPE 8".
    var prescriptionSummary: String {
        var parts: [String] = []
        if let sets {
            if let lo = repsLow {
                let reps = (repsHigh != nil && repsHigh != lo) ? "\(lo)–\(repsHigh!)" : "\(lo)"
                parts.append("\(sets) × \(reps)")
            } else {
                parts.append("\(sets) sets")
            }
        }
        if let restSec { parts.append(restSec % 60 == 0 ? "\(restSec / 60)m" : "\(restSec)s") }
        if let rpeTimes10 {
            let v = Double(rpeTimes10) / 10
            parts.append("RPE \(v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(v))")
        }
        if let tempo { parts.append("T \(tempo.display)") }
        return parts.joined(separator: " · ")
    }
}
