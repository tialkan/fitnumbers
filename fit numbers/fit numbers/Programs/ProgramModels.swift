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

    /// Rewrites `order` to 0..<n, for the same reason `Block.renumberItems`
    /// does: `orderedBlocks` sorts on `order` and `sorted(by:)` is not stable.
    func renumberBlocks(excluding removed: Set<PersistentIdentifier> = []) {
        let survivors = blocks.filter { !removed.contains($0.id) }
            .sorted { $0.order < $1.order }
        for (i, block) in survivors.enumerated() where block.order != i {
            block.order = i
        }
    }

    /// The order value a newly appended block should take.
    var nextBlockOrder: Int { (blocks.map(\.order).max() ?? -1) + 1 }

    /// The group ids currently in use anywhere in this program.
    var usedGroupIds: Set<Int> {
        Set(blocks.flatMap { $0.items.compactMap(\.groupId) })
    }

    /// The lowest group id not yet in use, or `nil` when every one is taken.
    /// Ids have to stay within `limit` because the share format carries them
    /// in six bits with 0 meaning "not grouped": counting upwards from the
    /// highest in use would wrap to 0 at the 64th group, and that superset
    /// would silently disappear from the share code.
    func nextGroupId(limit: Int) -> Int? {
        let used = usedGroupIds
        return (1...limit).first { !used.contains($0) }
    }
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

    /// Rewrites `order` to 0..<n, closing the gaps deletions leave behind.
    /// `orderedItems` sorts on `order`, and `sorted(by:)` is not stable, so two
    /// items sharing an order would swap places unpredictably between
    /// evaluations — in the list and in the share code alike. `removed` names
    /// items already handed to `ModelContext.delete`, which may still appear in
    /// `items` until the context processes the change.
    func renumberItems(excluding removed: Set<PersistentIdentifier> = []) {
        let survivors = items.filter { !removed.contains($0.id) }
            .sorted { $0.order < $1.order }
        for (i, item) in survivors.enumerated() where item.order != i {
            item.order = i
        }
    }

    /// The order value a newly appended item should take.
    var nextItemOrder: Int { (items.map(\.order).max() ?? -1) + 1 }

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
