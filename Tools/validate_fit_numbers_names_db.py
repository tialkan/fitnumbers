#!/usr/bin/env python3
"""Structural and search QA for FitNumbersDB.sqlite."""

from __future__ import annotations

import json
import re
import sqlite3
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
LEGACY_DB = ROOT / "fit numbers/fit numbers/Resources/catalog.sqlite"
FIT_NUMBERS_DB = ROOT / "fit numbers/fit numbers/Resources/FitNumbersDB.sqlite"
EXPANSION = ROOT / "outputs/fit-numbers-catalog-v1/search-expansion.v1.json"
ADDITIONS = ROOT / "Tools/fit_numbers_names_additions.v1.json"


def fts_query(text: str) -> str:
    normalized = text.replace("ı", "i").replace("İ", "I").casefold()
    terms = re.findall(r"[^\W_]+", normalized, flags=re.UNICODE)
    return " AND ".join(f'"{term.replace(chr(34), chr(34) * 2)}"*' for term in terms)


def split_aliases(value: str) -> list[str]:
    return [part for part in value.split("|") if part]


def main() -> None:
    expansion = json.loads(EXPANSION.read_text(encoding="utf-8"))
    additions = json.loads(ADDITIONS.read_text(encoding="utf-8"))

    target = sqlite3.connect(f"file:{FIT_NUMBERS_DB}?mode=ro", uri=True)

    # The legacy catalogue is no longer shipped — the app is names-only now, so
    # it was removed from the bundle. Keep the comparison when a copy is around
    # (git history, a working checkout) and skip it loudly when it is not,
    # rather than failing on a file that is meant to be gone.
    legacy = (sqlite3.connect(f"file:{LEGACY_DB}?mode=ro", uri=True)
              if LEGACY_DB.exists() else None)

    total, minimum, maximum, unique_names = target.execute(
        "SELECT COUNT(*), MIN(id), MAX(id), COUNT(DISTINCT lower(name)) "
        "FROM exercise_name"
    ).fetchone()
    assert total >= 2305
    assert minimum == 1
    assert total == maximum == unique_names
    assert target.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
    assert target.execute("SELECT COUNT(*) FROM exercise_name_fts").fetchone()[0] == total

    if legacy is None:
        print("skip : legacy catalog.sqlite absent — id/name drift not compared")
    else:
        legacy_rows = legacy.execute(
            "SELECT id, name FROM exercise ORDER BY id"
        ).fetchall()
        target_legacy_rows = target.execute(
            "SELECT id, name FROM exercise_name WHERE id <= ? ORDER BY id",
            (len(legacy_rows),),
        ).fetchall()
        assert target_legacy_rows == legacy_rows, "A legacy ID changed its movement name."

    rows = target.execute(
        "SELECT id, name, alt_names FROM exercise_name ORDER BY id"
    ).fetchall()
    for exercise_id, name, alt_names in rows:
        aliases = split_aliases(alt_names)
        folded = [alias.casefold() for alias in aliases]
        assert name.strip() == name and name
        assert name.casefold() not in folded
        assert len(folded) == len(set(folded)), f"Duplicate alias at ID {exercise_id}"

    intended_aliases: list[tuple[int, str]] = []
    for item in [*expansion["aliases"], *additions["aliases"]]:
        intended_aliases.extend((int(item["id"]), alias) for alias in item["add"])
    for exercise_id, alias in intended_aliases:
        query = fts_query(alias)
        hits = {
            row[0]
            for row in target.execute(
                "SELECT rowid FROM exercise_name_fts WHERE exercise_name_fts MATCH ?",
                (query,),
            )
        }
        assert exercise_id in hits, f"Alias does not find ID {exercise_id}: {alias}"

    proposed_names = [item["name"] for item in expansion["new_rows"]]
    curated_names = [item["name"] for item in additions["new_names"]]
    for name in [*proposed_names, *curated_names]:
        exact = target.execute(
            "SELECT id FROM exercise_name WHERE name = ? COLLATE NOCASE", (name,)
        ).fetchone()
        assert exact is not None, f"Missing canonical movement: {name}"
        fts_hit = target.execute(
            "SELECT 1 FROM exercise_name_fts WHERE exercise_name_fts MATCH ? LIMIT 1",
            (fts_query(name),),
        ).fetchone()
        assert fts_hit is not None, f"FTS cannot find canonical movement: {name}"

    required_searches = [
        "chinup",
        "pullup",
        "pushup",
        "situp",
        "stepup",
        "skullcrusher",
        "ohp",
        "rdl",
        "nordic curl",
        "copenhagen plank",
        "meadows row",
        "belt squat",
        "tibialis raise",
        "dead hang",
        "shoulder car",
        "barfiks",
        "şınav",
        "göğüs",
        "kalça köprüsü",
        "kürek makinesi",
    ]
    for search in required_searches:
        count = target.execute(
            "SELECT COUNT(*) FROM exercise_name_fts WHERE exercise_name_fts MATCH ?",
            (fts_query(search),),
        ).fetchone()[0]
        assert count > 0, f"Required search has zero hits: {search}"

    if legacy is not None:
        legacy.close()
    target.close()
    print(
        "PASS: "
        f"{total} contiguous exercises; unique names; FTS synchronized; "
        f"{len(intended_aliases)} reviewed alias links; "
        f"{len(proposed_names) + len(curated_names)} appended movements."
    )


if __name__ == "__main__":
    main()
