//
//  CatalogStore.swift
//  fit numbers
//
//  Read-only access to the bundled FitNumbersDB.sqlite (FTS5 name search).
//  No third-party dependency — uses the system SQLite3 C API.
//
//  The catalogue is names and search aliases only: no muscle mappings, no
//  equipment, no descriptions, no source media. That is deliberate, and it is
//  why there is no filtering here beyond text.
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

actor CatalogStore {
    private var db: OpaquePointer?

    /// SQLite's compiled-in bound-variable ceiling is 999 on older builds;
    /// `exercises(ids:)` chunks well under it rather than assuming a caller
    /// keeps the list short.
    private static let maxBoundVariables = 500

    private static let columns = "id, code, name, alt_names"

    init?() {
        guard let url = Bundle.main.url(forResource: "FitNumbersDB", withExtension: "sqlite") else {
            assertionFailure("FitNumbersDB.sqlite missing from bundle")
            return nil
        }
        // Open read-only; the catalog is immutable at runtime.
        if sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) != SQLITE_OK {
            return nil
        }
    }

    deinit { if db != nil { sqlite3_close(db) } }

    // MARK: - Queries

    /// Name search. Empty text returns the whole catalogue ordered by name.
    func search(text: String, limit: Int = 0) -> [CatalogExercise] {
        let match = Self.ftsQuery(from: text)
        let useFTS = !match.isEmpty

        var sql = "SELECT e.id, e.code, e.name, e.alt_names FROM exercise_name e"
        if useFTS {
            sql += " JOIN exercise_name_fts f ON f.rowid = e.id"
                + " WHERE exercise_name_fts MATCH ?"
        }
        sql += " ORDER BY e.name COLLATE NOCASE"
        if limit > 0 { sql += " LIMIT \(limit)" }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        if useFTS { bindText(stmt, 1, match) }

        var out: [CatalogExercise] = []
        while sqlite3_step(stmt) == SQLITE_ROW { out.append(row(stmt)) }
        return out
    }

    func exercise(id: Int) -> CatalogExercise? {
        let sql = "SELECT \(Self.columns) FROM exercise_name WHERE id = ?"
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
        let sql = "SELECT \(Self.columns) FROM exercise_name WHERE id IN ("
            + placeholders(ids.count) + ")"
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
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM exercise_name", -1, &stmt, nil)
                == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int(stmt, 0)) : 0
    }

    /// A value from the catalogue's own metadata table, used for the credits
    /// screen so the wording travels with the data rather than the app.
    func metadata(_ key: String) -> String? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT value FROM catalog_metadata WHERE key = ?",
                                 -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, key)
        return sqlite3_step(stmt) == SQLITE_ROW ? col(stmt, 0) : nil
    }

    // MARK: - Row decoding

    private func row(_ stmt: OpaquePointer?) -> CatalogExercise {
        CatalogExercise(
            id: Int(sqlite3_column_int(stmt, 0)),
            code: col(stmt, 1),
            name: col(stmt, 2),
            altNames: splitPipe(col(stmt, 3))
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
    ///
    /// Search is prefix-based, which decides what may go in here. A rewrite is
    /// only allowed when it cannot lose results: either the typed word matches
    /// nothing, or the replacement is a prefix of it so the matches are a
    /// superset. The tempting singular/plural "fixes" fail that test and were
    /// dropped after measuring — "tricep" already finds the triceps exercises
    /// through the prefix, and rewriting it to "triceps" loses the ones named
    /// with the singular.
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
