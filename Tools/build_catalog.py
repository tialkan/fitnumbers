#!/usr/bin/env python3
"""
Fit Numbers — Catalog build script.

Reads the source Excel catalog ("Hareketler" sheet), maps the Turkish taxonomy
fields to canonical English, and emits a read-only SQLite database with an FTS5
search index that is bundled into the app.

Design notes:
- Exercise IDs are the permanent integer form of "HRK-0001" (-> 1). Never reused.
- Any taxonomy value missing from the mapping tables below raises a hard error,
  so we never silently ship mislabelled data.
- No images / GIF URLs are bundled (licensing + size); only attribution text.

Usage:
    python3 build_catalog.py [path/to/catalog.xlsx] [path/to/output.sqlite]
"""
import sys, os, re, glob, sqlite3, collections
import openpyxl

# ---------------------------------------------------------------------------
# Mapping tables (Turkish source -> canonical English). Verified against the
# full distinct-value sets of the 2,225-row catalog.
# ---------------------------------------------------------------------------

REGION = {
    "Üst kol": "Upper arms",
    "Üst bacak": "Upper legs",
    "Sırt": "Back",
    "Bel / core": "Core & lower back",
    "Göğüs": "Chest",
    "Omuz": "Shoulders",
    "Alt bacak": "Lower legs",
    "Ön kol": "Forearms",
    "Kardiyo / tüm vücut": "Cardio / full body",
    "Boyun": "Neck",
    "": "Unspecified",   # 733 rows carry no body region in the source
}

# Five source rows carry "45в°" where "45°" was meant — a degree sign that was
# encoded as UTF-8 and then read back as CP1251, leaving a stray Cyrillic "в"
# in names the user actually sees ("Sled 45в° Calf Press").
MOJIBAKE = {
    "в°": "°",
}


# Almost nobody searches for "Barbell Bench Press" — they type "bench press".
# Every leading equipment qualifier is stripped to produce a search alias, so
# the short form finds the exercise without anyone typing the equipment.
#
# These are aliases, deliberately not separate catalogue entries: 294 of the
# 1,109 shortenable names collapse onto only 109 short forms ("Bench Press"
# alone covers seven exercises, from band to Smith machine). A row called
# "Bench Press" would be ambiguous in the list and, worse, would throw away the
# equipment when a program is shared. As an alias the short form matches all
# seven and each exercise keeps its own identity.
NAME_PREFIXES = sorted(
    [
        "barbell", "dumbbell", "cable", "machine", "smith machine", "smith",
        "kettlebell", "band", "resistance band", "ez barbell", "ez-bar",
        "olympic barbell", "lever", "sled", "weighted", "assisted",
        "bodyweight", "trap bar", "landmine", "medicine ball", "stability ball",
        "exercise ball", "bosu ball", "suspension", "roller", "wheel",
    ],
    key=len,
    reverse=True,
)


def short_name(name: str) -> "str | None":
    """The name with leading equipment qualifiers removed, or None if that
    leaves nothing new to search for."""
    stripped = name
    changed = True
    while changed:
        changed = False
        for prefix in NAME_PREFIXES:
            if stripped.lower().startswith(prefix + " "):
                stripped = stripped[len(prefix) + 1:]
                changed = True
    stripped = stripped.strip()
    if not stripped or stripped.lower() == name.lower():
        return None
    # A one-word leftover like "Press" is too generic to help anyone.
    return stripped if len(stripped.split()) > 1 else None


def clean_text(value: str) -> str:
    """Repair known encoding damage in a user-visible string."""
    for bad, good in MOJIBAKE.items():
        value = value.replace(bad, good)
    return value


# 733 of the 2,225 source rows (every one of them from Exercemus) have an empty
# "Ana Bölge" but a perfectly good primary-muscle list, which left a third of the
# catalog filtered out of the muscle-group facet and labelled "Unspecified" in
# the UI. Region is derived from the first primary muscle instead.
#
# The table below started as the modal region of the already-labelled rows for
# each muscle, then had three entries corrected by hand — the empirical answer
# was wrong or unsupported in exactly these cases:
#
#   Shoulders  -> the only two labelled rows are "Incline Shoulder Raise"
#                 (Shoulders|Serratus anterior), rightly filed under Chest.
#                 Generalising that to all 112 shoulder exercises is nonsense.
#   Lower back -> its labelled rows are Lower back|Glutes compounds (deadlift,
#                 bridge) that follow Glutes to Upper legs. On its own it
#                 belongs to the region literally named for it.
#   Neck       -> no labelled row uses it as a primary muscle, so there was
#                 nothing to infer from.
REGION_FROM_MUSCLE = {
    "Quadriceps": "Upper legs",
    "Hamstrings": "Upper legs",
    "Glutes": "Upper legs",
    "Hip adductors": "Upper legs",
    "Hip abductors": "Upper legs",
    "Calves": "Lower legs",
    "Chest": "Chest",
    "Shoulders": "Shoulders",           # corrected
    "Triceps": "Upper arms",
    "Biceps": "Upper arms",
    "Forearms": "Forearms",
    "Lats": "Back",
    "Middle back": "Back",
    "Traps": "Back",
    "Lower back": "Core & lower back",  # corrected
    "Abs": "Core & lower back",
    "Neck": "Neck",                     # no data to infer from
}

EQUIP_CLASS = {
    "Serbest ağırlık": "Free weights",
    "Makine / kablo": "Machine / cable",
    "Vücut ağırlığı / ekipmansız": "Bodyweight",
    "Taşınabilir / yardımcı ekipman": "Portable / accessory",
    "Kardiyo makinesi": "Cardio machine",
    "Özel / strongman ekipmanı": "Specialty / strongman",
}

ENVIRONMENT = {
    "Ev – ekipmanla": "Home (with equipment)",
    "Genellikle salon": "Usually gym",
    "Ev – ekipmansız": "Home (no equipment)",
    "Ekipmana / alana bağlı": "Depends on equipment/space",
    "Özel alan / salon": "Special area / gym",
}

FAMILY = {
    "Diğer / karma": "Other / mixed",
    "Kol izolasyonu": "Arm isolation",
    "Yatay itiş / göğüs": "Horizontal push / chest",
    "Esneme / mobilite": "Stretch / mobility",
    "Diz dominant / squat-lunge": "Knee dominant / squat-lunge",
    "Yatay çekiş": "Horizontal pull",
    "Core": "Core",
    "Dikey çekiş": "Vertical pull",
    "Olimpik kaldırış": "Olympic lift",
    "Pliyometrik": "Plyometric",
    "Kalça dominant / hinge": "Hip dominant / hinge",
    "Omuz / trapez izolasyonu": "Shoulder / trap isolation",
    "Alt vücut izolasyonu": "Lower-body isolation",
    "Dikey itiş": "Vertical push",
    "Kalça izolasyonu": "Hip isolation",
    "Lokomosyon / kondisyon": "Locomotion / conditioning",
    "Taşıma": "Carry",
    "Boyun": "Neck",
}

EQUIPMENT = {
    "Dumbbell": "Dumbbell", "Vücut ağırlığı": "Bodyweight", "Barbell": "Barbell",
    "Kablo": "Cable", "Ekipmansız": "No equipment", "Diğer": "Other",
    "Direnç bandı": "Resistance band", "Plakalı / leverage makine": "Plate-loaded / leverage machine",
    "Kettlebell": "Kettlebell", "Makine": "Machine", "Smith makinesi": "Smith machine",
    "Ek ağırlık": "Added weight", "Denge topu": "Stability ball", "Sağlık topu": "Medicine ball",
    "EZ bar": "EZ bar", "Destekli makine / yardım": "Assisted machine", "Sled / kızak": "Sled",
    "Bench / sehpa": "Bench", "Egzersiz topu": "Exercise ball", "Foam roller": "Foam roller",
    "Halat / ip": "Rope", "EZ curl bar": "EZ curl bar", "Roller": "Roller",
    "BOSU topu": "BOSU ball", "Eliptik bisiklet": "Elliptical", "Olimpik bar": "Olympic bar",
    "Ab wheel": "Ab wheel", "Üst vücut ergometresi": "Upper-body ergometer", "SkiErg": "SkiErg",
    "Çekiç": "Hammer", "Sabit bisiklet": "Stationary bike", "Lastik": "Tire",
    "Trap Bar": "Trap bar", "Merdiven makinesi": "Stair machine",
}

MUSCLE = {
    # Turkish sources
    "Göğüs": "Chest", "Karın": "Abs", "Triceps": "Triceps", "Biceps": "Biceps",
    "Quadriceps": "Quadriceps", "Kalça": "Glutes", "Deltoidler": "Deltoids",
    "Latissimus / kanatlar": "Lats", "Omuzlar": "Shoulders", "Hamstring": "Hamstrings",
    "Üst sırt": "Upper back", "Baldır": "Calves", "Ön kollar": "Forearms",
    "Orta sırt": "Middle back", "Kardiyovasküler sistem": "Cardiovascular system",
    "Bel": "Lower back", "Trapez": "Traps", "Omurga çevresi": "Spinal erectors",
    "Kalça addüktörleri": "Hip adductors", "Kalça abdüktörleri": "Hip abductors",
    "Brachialis": "Brachialis", "Serratus anterior": "Serratus anterior",
    "Levator scapulae": "Levator scapulae", "Core": "Core", "Kalça fleksörleri": "Hip flexors",
    "Oblikler": "Obliques", "Rhomboidler": "Rhomboids", "Trapezius": "Traps",
    "Ayak bileği stabilizatörleri": "Ankle stabilizers", "Kalça fleksörü": "Hip flexors",
    # English sources (kept/normalised)
    "Neck": "Neck", "Rear Deltoids": "Rear deltoids", "Soleus": "Soleus",
    "Ankles": "Ankles", "Back": "Back", "Feet": "Feet", "Rotator Cuff": "Rotator cuff",
    "Latissimus Dorsi": "Lats", "Upper Chest": "Upper chest", "Wrists": "Wrists",
    "Wrist Extensors": "Wrist extensors", "Wrist Flexors": "Wrist flexors",
    "Abdominals": "Abs", "Sternocleidomastoid": "Sternocleidomastoid", "Hands": "Hands",
    "Groin": "Groin", "Grip Muscles": "Grip", "Lower Abs": "Lower abs",
    "Inner Thighs": "Inner thighs", "Shins": "Shins",
}

ATTRIBUTION = {
    "AscendAPI atfı gerekli; ticari olmayan kullanım.":
        "Attribution to AscendAPI (ExerciseDB) required; non-commercial use.",
    "Exercemus kaynak kayıt lisansına tabidir.":
        "Subject to the Exercemus source-record license.",
    "AscendAPI atfı gerekli; ticari olmayan kullanım. | Exercemus kaynak kayıt lisansına tabidir.":
        "Attribution to AscendAPI (ExerciseDB) required; non-commercial use. | "
        "Subject to the Exercemus source-record license.",
    # wger.de entry is already English (CC-BY-SA 3.0) — left as-is via fallback.
}

CATEGORY = {  # "Kategori (EN)" already English; identity + guard
    "Strength": "Strength", "Calisthenics": "Calisthenics", "Stretching": "Stretching",
    "Plyometrics": "Plyometrics", "Olympic Weightlifting": "Olympic Weightlifting",
    "Cardio": "Cardio", "Strongman": "Strongman",
}


def split_multi(v):
    if v is None:
        return []
    return [p.strip() for p in str(v).replace(";", ",").split(",") if p.strip()]


def map_one(table, value, field):
    if value not in table:
        raise SystemExit(f"[UNMAPPED] {field}: {value!r} — add it to the mapping table.")
    return table[value]


def map_many(table, values, field):
    out = []
    for v in values:
        m = map_one(table, v, field)
        if m not in out:
            out.append(m)
    return out


def add_generic_entries(db, next_id):
    """Add one equipment-agnostic entry per movement that has several
    equipment variants.

    "Bench Press" is a real thing to want in a program: seven catalogue rows
    are a bench press with a different implement, and someone who does not
    care which bar it was should be able to say so. These entries are derived,
    not padding — a movement only gets one when at least two variants of it
    exist, so the 815 names that shorten uniquely are deliberately skipped.
    Adding "Lateral Raise" beside the single "Cable Lateral Raise" would show
    the same exercise twice and grow the count without adding anything.

    New ids are appended after the highest existing one and never reuse a
    number, so share codes written before this ran still resolve.
    """
    rows = db.execute(
        "SELECT id, name, category, region, equip_class, primary_muscles,"
        " secondary_muscles, equipment, environment, family FROM exercise"
    ).fetchall()
    taken = {name.lower() for _, name, *_ in rows}

    groups = collections.defaultdict(list)
    for row in rows:
        if (short := short_name(row[1])):
            groups[short].append(row)

    def modal(values):
        return collections.Counter(values).most_common(1)[0][0]

    def union(values):
        out = []
        for value in values:
            for part in (value or "").split("|"):
                if part and part not in out:
                    out.append(part)
        return "|".join(out)

    insert = (
        "INSERT INTO exercise (id, code, name, alt_names, category, region,"
        " equip_class, primary_muscles, secondary_muscles, equipment,"
        " environment, family, attribution) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)"
    )
    added = 0
    for short, variants in sorted(groups.items()):
        if len(variants) < 2 or short.lower() in taken:
            continue
        db.execute(insert, (
            next_id,
            f"HRK-{next_id:04d}",
            short,
            "",
            modal(v[2] for v in variants),
            modal(v[3] for v in variants),
            # The variants span several equipment classes; the commonest one
            # keeps the facet filter useful, and the equipment column below
            # lists every implement this movement is done with.
            modal(v[4] for v in variants),
            union(v[5] for v in variants),
            union(v[6] for v in variants),
            union(v[7] for v in variants),
            union(v[8] for v in variants),
            modal(v[9] for v in variants),
            # Derived here rather than taken from a source, and said so.
            "Generic variant compiled by Fit Numbers from the entries above.",
        ))
        next_id += 1
        added += 1
    return added


def find_source():
    if len(sys.argv) > 1 and os.path.exists(sys.argv[1]):
        return sys.argv[1]
    roots = [
        "/sessions/wizardly-eloquent-pascal/mnt/fit numbers",
        os.path.expanduser("~/Documents/GitHub/fit numbers"),
        ".",
    ]
    for r in roots:
        hits = glob.glob(os.path.join(r, "**", "*ana-katalog*.xlsx"), recursive=True)
        if hits:
            return hits[0]
    raise SystemExit("Source xlsx not found. Pass its path as the first argument.")


def main():
    src = find_source()
    out = sys.argv[2] if len(sys.argv) > 2 else "catalog.sqlite"
    print(f"Source : {src}")
    print(f"Output : {out}")

    ws = openpyxl.load_workbook(src, read_only=True)["Hareketler"]
    rows = ws.iter_rows(min_row=4, values_only=True)
    header = next(rows)
    idx = {h: i for i, h in enumerate(header)}
    data = [r for r in rows if r[idx["Hareket ID"]]]
    print(f"Rows   : {len(data)}")

    if os.path.exists(out):
        os.remove(out)
    db = sqlite3.connect(out)
    db.executescript(
        """
        PRAGMA journal_mode = DELETE;
        CREATE TABLE exercise (
            id            INTEGER PRIMARY KEY,   -- HRK-0001 -> 1
            code          TEXT NOT NULL,
            name          TEXT NOT NULL,
            alt_names     TEXT,                  -- '|' separated
            category      TEXT NOT NULL,
            region        TEXT NOT NULL,
            equip_class   TEXT NOT NULL,
            primary_muscles   TEXT,              -- '|' separated
            secondary_muscles TEXT,
            equipment     TEXT,                  -- '|' separated
            environment   TEXT,                  -- '|' separated
            family        TEXT NOT NULL,
            attribution   TEXT
        );
        CREATE INDEX ix_region      ON exercise(region);
        CREATE INDEX ix_equip_class ON exercise(equip_class);
        CREATE VIRTUAL TABLE exercise_fts USING fts5(
            name, alt_names, content='exercise', content_rowid='id',
            tokenize = 'unicode61 remove_diacritics 2'
        );
        """
    )

    def code_to_id(code):
        m = re.search(r"(\d+)", str(code))
        if not m:
            raise SystemExit(f"Bad Hareket ID: {code!r}")
        return int(m.group(1))

    seen = set()
    short_alias_count = 0
    unmapped_muscles = collections.Counter()
    insert = (
        "INSERT INTO exercise (id, code, name, alt_names, category, region, equip_class,"
        " primary_muscles, secondary_muscles, equipment, environment, family, attribution)"
        " VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)"
    )
    for r in data:
        code = str(r[idx["Hareket ID"]]).strip()
        eid = code_to_id(code)
        if eid in seen:
            raise SystemExit(f"Duplicate exercise id {eid} ({code})")
        seen.add(eid)

        name = clean_text(str(r[idx["Hareket Adı (EN)"]]).strip())
        alt = [clean_text(a) for a in split_multi(r[idx["Alternatif Adlar"]])]
        if (short := short_name(name)) and short.lower() not in {a.lower() for a in alt}:
            alt.append(short)
            short_alias_count += 1
        # These are English names; a Cyrillic character means new encoding
        # damage that clean_text does not know about yet.
        for text in [name, *alt]:
            if any("Ѐ" <= ch <= "ӿ" for ch in text):
                raise SystemExit(f"Undecoded text in {code}: {text!r}")
        category = map_one(CATEGORY, split_multi(r[idx["Kategori (EN)"]])[0], "Category")
        region_raw = r[idx["Ana Bölge"]]
        region = map_one(REGION, str(region_raw).strip() if region_raw else "", "Region")
        equip_class = map_one(EQUIP_CLASS, str(r[idx["Ekipman Sınıfı"]]).strip(), "EquipClass")
        prim = map_many(MUSCLE, split_multi(r[idx["Ana Kaslar"]]), "Muscle")
        if region == "Unspecified" and prim:
            region = REGION_FROM_MUSCLE.get(prim[0], "Unspecified")
            if region == "Unspecified":
                unmapped_muscles[prim[0]] += 1
        sec = map_many(MUSCLE, split_multi(r[idx["İkincil Kaslar"]]), "Muscle")
        equip = map_many(EQUIPMENT, split_multi(r[idx["Ekipman"]]), "Equipment")
        env = map_many(ENVIRONMENT, split_multi(r[idx["Uygulama Ortamı"]]), "Environment")
        family = map_one(FAMILY, str(r[idx["Hareket Ailesi"]]).strip(), "Family")
        attribution = (str(r[idx["Lisans / Atıf"]]).strip()
                       if r[idx["Lisans / Atıf"]] else "")
        attribution = ATTRIBUTION.get(attribution, attribution)

        db.execute(insert, (
            eid, code, name, "|".join(alt), category, region, equip_class,
            "|".join(prim), "|".join(sec), "|".join(equip), "|".join(env),
            family, attribution,
        ))

    generic_count = add_generic_entries(db, next_id=max(seen) + 1)

    db.execute(
        "INSERT INTO exercise_fts (rowid, name, alt_names) "
        "SELECT id, name, replace(alt_names,'|',' ') FROM exercise"
    )
    db.execute("INSERT INTO exercise_fts(exercise_fts) VALUES('optimize')")
    db_total = db.execute("SELECT COUNT(*) FROM exercise").fetchone()[0]
    db.commit()
    db.execute("VACUUM")
    db.close()

    # A muscle with no entry in REGION_FROM_MUSCLE would silently leave rows
    # filtered out of the muscle-group facet, which is the defect this whole
    # mapping exists to fix. Fail loudly instead.
    if unmapped_muscles:
        raise SystemExit(
            "Region could not be derived for these primary muscles; add them to "
            "REGION_FROM_MUSCLE:\n  "
            + "\n  ".join(f"{m} ({n} rows)" for m, n in unmapped_muscles.most_common())
        )

    size = os.path.getsize(out)
    print(f"Aliases: {short_alias_count} short-name search aliases added")
    print(f"Generic: {generic_count} equipment-agnostic entries added")
    total = db_total
    print(f"Done   : {total} exercises, {size/1024:.0f} KB -> {out}")


if __name__ == "__main__":
    main()
