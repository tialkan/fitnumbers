#!/usr/bin/env python3
"""Build the names-only Fit Numbers exercise catalogue.

The app's legacy catalogue remains untouched. This builder preserves every
existing numeric ID (share codes depend on them), merges reviewed search
aliases, and appends new movement names with contiguous IDs.

Usage:
    python3 Tools/build_fit_numbers_names_db.py
"""

from __future__ import annotations

import hashlib
import json
import os
import sqlite3
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOURCE_DB = ROOT / "fit numbers/fit numbers/Resources/catalog.sqlite"
SEARCH_EXPANSION = ROOT / "outputs/fit-numbers-catalog-v1/search-expansion.v1.json"
CURATED_ADDITIONS = ROOT / "Tools/fit_numbers_names_additions.v1.json"
OUTPUT_DB = ROOT / "fit numbers/fit numbers/Resources/FitNumbersDB.sqlite"


def split_aliases(value: str | None) -> list[str]:
    if not value:
        return []
    return [part.strip() for part in value.split("|") if part.strip()]


def merge_aliases(name: str, existing: list[str], additions: list[str]) -> list[str]:
    seen = {name.casefold()}
    merged: list[str] = []
    for alias in [*existing, *additions]:
        alias = alias.strip()
        key = alias.casefold()
        if alias and key not in seen:
            seen.add(key)
            merged.append(alias)
    return merged


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def build() -> tuple[int, int, str]:
    if not SOURCE_DB.exists():
        raise SystemExit(f"Missing source catalogue: {SOURCE_DB}")

    expansion = json.loads(SEARCH_EXPANSION.read_text(encoding="utf-8"))
    curated = json.loads(CURATED_ADDITIONS.read_text(encoding="utf-8"))

    source = sqlite3.connect(f"file:{SOURCE_DB}?mode=ro", uri=True)
    source.row_factory = sqlite3.Row
    source_rows = source.execute(
        "SELECT id, code, name, alt_names FROM exercise ORDER BY id"
    ).fetchall()
    source.close()

    if not source_rows:
        raise SystemExit("The source catalogue is empty.")
    if [row["id"] for row in source_rows] != list(range(1, len(source_rows) + 1)):
        raise SystemExit("Legacy IDs are not contiguous; refusing to alter share-code identity.")

    alias_additions: dict[int, list[str]] = {}
    for item in [*expansion["aliases"], *curated["aliases"]]:
        alias_additions.setdefault(int(item["id"]), []).extend(item["add"])

    known_ids = {row["id"] for row in source_rows}
    unknown_alias_ids = sorted(set(alias_additions) - known_ids)
    if unknown_alias_ids:
        raise SystemExit(f"Alias additions reference unknown IDs: {unknown_alias_ids}")

    output_rows: list[tuple[int, str, str, str]] = []
    names: set[str] = set()
    for row in source_rows:
        name = row["name"].strip()
        key = name.casefold()
        if key in names:
            raise SystemExit(f"Duplicate legacy name: {name}")
        names.add(key)
        aliases = merge_aliases(
            name,
            split_aliases(row["alt_names"]),
            alias_additions.get(row["id"], []),
        )
        output_rows.append((row["id"], row["code"], name, "|".join(aliases)))

    proposed_rows = sorted(expansion["new_rows"], key=lambda item: int(item["id"]))
    expected_next = len(output_rows) + 1
    if proposed_rows and int(proposed_rows[0]["id"]) != expected_next:
        raise SystemExit(
            f"Expansion must start at {expected_next}, got {proposed_rows[0]['id']}"
        )

    for item in proposed_rows:
        exercise_id = int(item["id"])
        if exercise_id != len(output_rows) + 1:
            raise SystemExit(f"Non-contiguous expansion ID: {exercise_id}")
        name = item["name"].strip()
        if name.casefold() in names:
            raise SystemExit(f"Expansion name already exists: {name}")
        names.add(name.casefold())
        aliases = merge_aliases(name, [], split_aliases(item.get("alt_names")))
        output_rows.append((exercise_id, item["code"], name, "|".join(aliases)))

    for item in curated["new_names"]:
        exercise_id = len(output_rows) + 1
        name = item["name"].strip()
        if name.casefold() in names:
            raise SystemExit(f"Curated name already exists: {name}")
        names.add(name.casefold())
        aliases = merge_aliases(name, [], item.get("alt_names", []))
        output_rows.append(
            (exercise_id, f"HRK-{exercise_id:04d}", name, "|".join(aliases))
        )

    OUTPUT_DB.parent.mkdir(parents=True, exist_ok=True)
    temporary = OUTPUT_DB.with_suffix(".sqlite.tmp")
    if temporary.exists():
        temporary.unlink()

    db = sqlite3.connect(temporary)
    db.executescript(
        """
        PRAGMA journal_mode = DELETE;
        PRAGMA foreign_keys = ON;

        CREATE TABLE catalog_metadata (
            key   TEXT PRIMARY KEY,
            value TEXT NOT NULL
        ) WITHOUT ROWID;

        CREATE TABLE exercise_name (
            id        INTEGER PRIMARY KEY,
            code      TEXT NOT NULL UNIQUE,
            name      TEXT NOT NULL COLLATE NOCASE UNIQUE,
            alt_names TEXT NOT NULL DEFAULT ''
        );

        CREATE VIRTUAL TABLE exercise_name_fts USING fts5(
            name,
            alt_names,
            content='exercise_name',
            content_rowid='id',
            tokenize='unicode61 remove_diacritics 2'
        );
        """
    )
    db.executemany(
        "INSERT INTO exercise_name(id, code, name, alt_names) VALUES(?,?,?,?)",
        output_rows,
    )
    db.execute(
        "INSERT INTO exercise_name_fts(rowid, name, alt_names) "
        "SELECT id, "
        "replace(replace(name, 'ı', 'i'), 'İ', 'I'), "
        "replace(replace(replace(alt_names, '|', ' '), 'ı', 'i'), 'İ', 'I') "
        "FROM exercise_name"
    )
    db.execute("INSERT INTO exercise_name_fts(exercise_name_fts) VALUES('optimize')")

    metadata = {
        "catalog_name": "Fit Numbers DB",
        "catalog_version": "1.0.0",
        "schema_version": "1",
        "data_scope": "Exercise names and search aliases only",
        "id_policy": "IDs are permanent, contiguous, and never reused",
        "language": "Canonical names are English; aliases may be multilingual",
        "curation_note": (
            "Common exercise terminology curated and expanded by Fit Numbers. "
            "No descriptions, instructions, images, muscle mappings, or source media are included."
        ),
        "rights_note": (
            "Individual short exercise names are treated as common factual terminology. "
            "The compilation and future additions require project-level legal review before "
            "a claim of exclusive or fully independent database rights is made."
        ),
    }
    db.executemany(
        "INSERT INTO catalog_metadata(key, value) VALUES(?,?)",
        sorted(metadata.items()),
    )

    total = db.execute("SELECT COUNT(*) FROM exercise_name").fetchone()[0]
    maximum = db.execute("SELECT MAX(id) FROM exercise_name").fetchone()[0]
    unique_names = db.execute(
        "SELECT COUNT(DISTINCT lower(name)) FROM exercise_name"
    ).fetchone()[0]
    fts_rows = db.execute("SELECT COUNT(*) FROM exercise_name_fts").fetchone()[0]
    if not (total == maximum == unique_names == fts_rows):
        raise SystemExit(
            "Integrity failure: "
            f"total={total}, max_id={maximum}, unique={unique_names}, fts={fts_rows}"
        )
    if db.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
        raise SystemExit("SQLite integrity_check failed.")

    alias_count = sum(len(split_aliases(row[3])) for row in output_rows)
    db.commit()
    db.execute("VACUUM")
    db.close()
    os.replace(temporary, OUTPUT_DB)
    return total, alias_count, sha256(OUTPUT_DB)


if __name__ == "__main__":
    count, aliases, digest = build()
    print(f"Fit Numbers DB: {count} exercises, {aliases} aliases")
    print(f"Output: {OUTPUT_DB}")
    print(f"SHA-256: {digest}")
