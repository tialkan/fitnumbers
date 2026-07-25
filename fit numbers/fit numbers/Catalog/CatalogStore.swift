//
//  CatalogStore.swift
//  fit numbers
//
//  Read-only access to the bundled catalog.sqlite (FTS5 search + faceted
//  filtering). No third-party dependency — uses the system SQLite3 C API.
//
//  An actor, so queries never run on the main thread: an unfiltered search
//  decodes every row in the catalogue, which is far too much to do while the
//  user is typing. Callers `await` and stay responsive.
//

import Foundation
import SQLite3

/// SQLite's "copy this buffer" sentinel. `nonisolated(unsafe)` because the
/// project compiles with `-default-isolation=MainActor`, which would otherwise
/// bind this to the main actor and put it out of reach of the `CatalogStore`
/// actor. It is an immutable C function pointer, so sharing it is safe.
private nonisolated(unsafe) let SQLITE_TRANSIENT =
    unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Filter selection passed to the catalog query.
struct ExerciseFilter: Equatable, Hashable, Sendable {
    var regions: Set<MuscleRegion> = []
    var classes: Set<EquipmentClass> = []
    var environments: Set<TrainingEnvironment> = []

    var isEmpty: Bool { regions.isEmpty && classes.isEmpty && environments.isEmpty }
}

actor CatalogStore {
    private var db: OpaquePointer?

    /// SQLite's compiled-in bound-variable ceiling is 999 on older builds;
    /// `exercises(ids:)` chunks well under it rather than assuming a caller
    /// keeps the list short.
    private static let maxBoundVariables = 500

    init?() {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "sqlite") else {
            assertionFailure("catalog.sqlite missing from bundle")
            return nil
        }
        // Open read-only; the catalog is immutable at runtime.
        if sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) != SQLITE_OK {
            return nil
        }
    }

    deinit { if db != nil { sqlite3_close(db) } }

    // MARK: - Queries

    /// Search + filter. Empty text and empty filter returns the full catalog
    /// ordered by name.
    func search(text: String, filter: ExerciseFilter, limit: Int = 0) -> [CatalogExercise] {
        let match = Self.ftsQuery(from: text)
        let useFTS = !match.isEmpty

        var sql = """
        SELECT e.id, e.code, e.name, e.alt_names, e.category, e.region, e.equip_class, \
        e.primary_muscles, e.secondary_muscles, e.equipment, e.environment, e.family, e.attribution \
        FROM exercise e
        """
        if useFTS {
            sql += " JOIN exercise_fts f ON f.rowid = e.id"
        }

        var clauses: [String] = []
        if useFTS { clauses.append("exercise_fts MATCH ?") }
        if !filter.regions.isEmpty {
            clauses.append("e.region IN (" + placeholders(filter.regions.count) + ")")
        }
        if !filter.classes.isEmpty {
            clauses.append("e.equip_class IN (" + placeholders(filter.classes.count) + ")")
        }
        if !filter.environments.isEmpty {
            let ors = filter.environments.map { _ in "e.environment LIKE ?" }.joined(separator: " OR ")
            clauses.append("(" + ors + ")")
        }
        if !clauses.isEmpty { sql += " WHERE " + clauses.joined(separator: " AND ") }
        sql += " ORDER BY e.name COLLATE NOCASE"
        if limit > 0 { sql += " LIMIT \(limit)" }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var pos: Int32 = 1
        if useFTS { bindText(stmt, pos, match); pos += 1 }
        for r in filter.regions { bindText(stmt, pos, r.rawValue); pos += 1 }
        for c in filter.classes { bindText(stmt, pos, c.rawValue); pos += 1 }
        for e in filter.environments { bindText(stmt, pos, "%\(e.rawValue)%"); pos += 1 }

        var out: [CatalogExercise] = []
        while sqlite3_step(stmt) == SQLITE_ROW { out.append(row(stmt)) }
        return out
    }

    func exercise(id: Int) -> CatalogExercise? {
        let sql = """
        SELECT id, code, name, alt_names, category, region, equip_class, \
        primary_muscles, secondary_muscles, equipment, environment, family, attribution \
        FROM exercise WHERE id = ?
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(id))
        return sqlite3_step(stmt) == SQLITE_ROW ? row(stmt) : nil
    }

    /// Bulk lookup used by share-code import to resolve referenced ids.
    func exercises(ids: [Int]) -> [Int: CatalogExercise] {
        var map: [Int: CatalogExercise] = [:]
        var start = ids.startIndex
        while start < ids.endIndex {
            let end = min(start + Self.maxBoundVariables, ids.endIndex)
            lookUp(Array(ids[start..<end]), into: &map)
            start = end
        }
        return map
    }

    private func lookUp(_ ids: [Int], into map: inout [Int: CatalogExercise]) {
        guard !ids.isEmpty else { return }
        let sql = "SELECT id, code, name, alt_names, category, region, equip_class, " +
        "primary_muscles, secondary_muscles, equipment, environment, family, attribution " +
        "FROM exercise WHERE id IN (" + placeholders(ids.count) + ")"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        for (i, id) in ids.enumerated() { sqlite3_bind_int(stmt, Int32(i + 1), Int32(id)) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let ex = row(stmt); map[ex.id] = ex
        }
    }

    /// How many exercises are bundled. Read rather than hardcoded: the number
    /// is shown to the user, and a literal goes stale the moment the catalogue
    /// is rebuilt.
    func exerciseCount() -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM exercise", -1, &stmt, nil) == SQLITE_OK
        else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int(stmt, 0)) : 0
    }

    /// Distinct source/license strings across the catalog, most common first.
    /// Used by the credits/attribution screen.
    func distinctAttributions() -> [String] {
        let sql = "SELECT attribution, COUNT(*) c FROM exercise " +
        "WHERE attribution <> '' GROUP BY attribution ORDER BY c DESC"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW { out.append(col(stmt, 0)) }
        return out
    }

    // MARK: - Row decoding

    private func row(_ stmt: OpaquePointer?) -> CatalogExercise {
        let id = Int(sqlite3_column_int(stmt, 0))
        let code = col(stmt, 1)
        let name = col(stmt, 2)
        let alt = splitPipe(col(stmt, 3))
        let category = col(stmt, 4)
        let region = MuscleRegion(rawValue: col(stmt, 5)) ?? .unspecified
        let equipClass = EquipmentClass(rawValue: col(stmt, 6)) ?? .specialty
        let prim = splitPipe(col(stmt, 7))
        let sec = splitPipe(col(stmt, 8))
        let equip = splitPipe(col(stmt, 9))
        let envs = splitPipe(col(stmt, 10)).compactMap { TrainingEnvironment(rawValue: $0) }
        let family = col(stmt, 11)
        let attribution = col(stmt, 12)
        return CatalogExercise(
            id: id, code: code, name: name, altNames: alt, category: category,
            region: region, equipmentClass: equipClass, primaryMuscles: prim,
            secondaryMuscles: sec, equipment: equip, environments: envs,
            family: family, attribution: attribution
        )
    }

    // MARK: - Helpers

    private func col(_ stmt: OpaquePointer?, _ i: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, i) else { return "" }
        return String(cString: c)
    }

    private func splitPipe(_ s: String) -> [String] {
        s.isEmpty ? [] : s.split(separator: "|").map(String.init)
    }

    private func placeholders(_ n: Int) -> String {
        Array(repeating: "?", count: n).joined(separator: ",")
    }

    private func bindText(_ stmt: OpaquePointer?, _ pos: Int32, _ value: String) {
        sqlite3_bind_text(stmt, pos, value, -1, SQLITE_TRANSIENT)
    }

    /// Spellings people actually type, mapped to the one the catalogue uses.
    ///
    /// "dumbell" with one b matches nothing, which reads as a broken search
    /// rather than a typo — and it is the most misspelled word in a gym.
    /// Correcting the query rather than adding aliases fixes every exercise at
    /// once and needs no catalogue rebuild.
    ///
    /// Search is prefix-based, which decides what may go in here. A rewrite is
    /// only allowed when it cannot lose results: either the typed word matches
    /// nothing, or the replacement is a prefix of it so the matches are a
    /// superset. The tempting singular/plural "fixes" fail that test and were
    /// dropped after measuring — "tricep" already finds 116 exercises through
    /// the prefix and rewriting it to "triceps" drops that to 94, and "lat"
    /// finds 65 (including "lateral") while "lats" finds none.
    private static let spellings: [String: String] = [
        // Typed word matches nothing at all.
        "dumbell": "dumbbell",
        "dumbel": "dumbbell",
        "dumbells": "dumbbell",
        "dumbels": "dumbbell",
        "barbells": "barbell",
        "kettleball": "kettlebell",
        // Replacement is a prefix of the typed word, so this only widens.
        "dumbbells": "dumbbell",
        "squats": "squat",
        "deadlifts": "deadlift",
        "lunges": "lunge",
    ]

    /// Exposed so the tests can prove every entry obeys the rule above.
    static var spellingCorrections: [String: String] { spellings }

    /// Folds the query into the same shape the index is built in.
    ///
    /// The catalogue is tokenised with `remove_diacritics 2`, so its tokens are
    /// already stripped; the query has to be stripped identically or a Turkish
    /// keyboard finds nothing. Diacritic folding alone is not enough: it fixes
    /// `İ`, `ş`, `ğ`, `ç`, `ö` and `ü`, but `ı` is a letter in its own right
    /// rather than an `i` with something removed, so it survives folding and
    /// has to be mapped by hand. Autocorrect turns "incline" into "Inclıne" on
    /// a Turkish keyboard, and without this the search comes back empty.
    private static func fold(_ text: String) -> String {
        text
            .replacingOccurrences(of: "ı", with: "i")
            .replacingOccurrences(of: "İ", with: "i")
            .folding(options: [.diacriticInsensitive, .caseInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Build a safe FTS5 prefix query from free user text: alphanumeric tokens
    /// only, each folded, spell-corrected and turned into a prefix term
    /// ("Inclıne dumbell press" -> `incline* dumbbell* press*`).
    static func ftsQuery(from text: String) -> String {
        let tokens = fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !tokens.isEmpty else { return "" }
        return tokens
            .map { spellings[$0] ?? $0 }
            .map { "\($0)*" }
            .joined(separator: " ")
    }
}
