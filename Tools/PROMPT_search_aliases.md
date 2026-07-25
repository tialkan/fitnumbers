# Task: expand the Fit Numbers exercise catalogue so people find things they search for

You are extending the search coverage of a bundled, read-only exercise catalogue
for an iOS app. Your output is **data**, not app code.

## The catalogue

SQLite, shipped inside the app, currently **2,305 exercises**, ids **1–2305**,
contiguous with no gaps.

```sql
CREATE TABLE exercise (
    id                INTEGER PRIMARY KEY,  -- permanent, e.g. HRK-0149 -> 149
    code              TEXT NOT NULL,        -- "HRK-0149"
    name              TEXT NOT NULL,        -- shown in the UI, must be unique
    alt_names         TEXT,                 -- '|' separated search aliases
    category          TEXT NOT NULL,
    region            TEXT NOT NULL,
    equip_class       TEXT NOT NULL,
    primary_muscles   TEXT,                 -- '|' separated
    secondary_muscles TEXT,
    equipment         TEXT,                 -- '|' separated
    environment       TEXT,                 -- '|' separated
    family            TEXT NOT NULL,
    attribution       TEXT
);

CREATE VIRTUAL TABLE exercise_fts USING fts5(
    name, alt_names, content='exercise', content_rowid='id',
    tokenize = 'unicode61 remove_diacritics 2'
);
```

Example row:

```
id=149  name="Barbell Bench Press"  alt_names="Bench Press"
id=2228 name="Bench Press"  equipment="Bench|Resistance band|Barbell|Cable|Dumbbell|Machine|Smith machine"
```

Closed vocabularies — never invent a new value for these:

- `region`: Back, Cardio / full body, Chest, Core & lower back, Forearms,
  Lower legs, Neck, Shoulders, Upper arms, Upper legs
- `equip_class`: Bodyweight, Cardio machine, Free weights, Machine / cable,
  Portable / accessory, Specialty / strongman

## How search actually works — read this before proposing anything

The app turns typed text into an FTS5 query of **prefix terms joined by AND**:
`"incline dumbbell press"` becomes `incline* dumbbell* press*`. Three
consequences decide what is worth adding:

1. **Word order does not matter.** `incline* dumbbell*` already matches
   "Dumbbell Incline Bench Press". Never add a reordered alias.
2. **A shorter typed word already matches a longer indexed one.** `bench*`
   matches "Bench Press". Never add an alias that is a prefix of something
   already indexed — it is dead weight.
3. **Punctuation splits tokens, so joined spellings do not match.** "Pull-up"
   indexes as `pull` + `up`, so someone typing `pullup` gets nothing. Joined
   and split spellings are genuinely different and both are worth having.

Before proposing any alias, ask: *does the existing index already match this?*
If yes, drop it.

## What already exists — do not redo it

- **1,029 short-name aliases.** Leading equipment words are already stripped:
  barbell, dumbbell, cable, machine, smith machine, smith, kettlebell, band,
  resistance band, ez barbell, ez-bar, olympic barbell, lever, sled, weighted,
  assisted, bodyweight, trap bar, landmine, medicine ball, stability ball,
  exercise ball, bosu ball, suspension, roller, wheel.
  So "Bench Press" is already an alias of "Barbell Bench Press".
- **80 generic entries** (ids 2226–2305) for movements with two or more
  equipment variants: Bench Press, Squat, Bent Over Row, Shoulder Press, etc.
- **Query-side spelling fixes** for `dumbell`, `dumbel`, `dumbells`, `dumbels`,
  `barbells`, `kettleball`, and plural→singular for squats/deadlifts/lunges.

## Measured gaps — these searches return nothing today

| Typed | Hits |
|---|---:|
| `chinup` | 0 |
| `ohp` | 0 |
| `rdl` | 0 |
| `göğüs` | 0 |
| `mekik` | 0 |
| `şınav` | 0 |
| `db press` | 1 |
| `skull crusher` | 2 vs `skullcrusher` 4 |

The Turkish ones matter most: the audience is Turkish and the catalogue is
entirely English, so **no Turkish exercise or muscle word finds anything at
all**. Note the tokenizer uses `remove_diacritics 2`, and the app additionally
maps `ı`/`İ` to `i` before querying, so write Turkish aliases in normal Turkish
spelling — "göğüs" and "gogus" both reach the index.

## What to produce

Two categories. Decide which each item belongs to using the rule below.

**A. Aliases** — an extra way to *find* an existing exercise. Default to this.
Add to that exercise's `alt_names`.

**B. New generic rows** — only when a movement is genuinely equipment-agnostic
**and has two or more existing equipment variants**. If only one exercise
shortens to the name, an alias is correct and a new row is wrong: it would show
the same exercise twice and grow the count without adding anything.

Cover at least:

- **Abbreviations and gym shorthand**: OHP, RDL, SLDL, BB/DB/KB, GHR, BOR,
  CGBP, JM press, pendlay, zercher, and so on.
- **Joined / split / hyphenated spellings**: pullup / pull-up / pull up,
  chinup, situp, pushup, stepup, skullcrusher, deadlift vs dead lift.
- **Common alternative names**: military press, hip thrust, good morning,
  preacher curl, hack squat, pendlay row, Romanian deadlift, Bulgarian split
  squat, Arnold press, face pull, upright row, calf raise.
- **Turkish names** for the common movements and every muscle group: göğüs,
  sırt, omuz, biceps/pazı, triceps/arka kol, bacak, kalça, karın, mekik,
  şınav, barfiks, çekiş, itiş, squat, dambıl, halter, kablo, makine.
- **Brand-neutral machine names** people actually say: leg press, leg curl,
  leg extension, pec deck, lat pulldown, cable crossover, smith squat.

## Rules you must not break

1. **Never change an existing `id`, `code` or `name`.** Share codes reference
   ids directly; a changed id silently resolves to the wrong exercise on
   someone else's phone.
2. **New ids start at 2306** and stay contiguous. Never reuse a number.
3. **`name` stays unique**, case-insensitively, across the whole table.
4. **Aliases must not duplicate** the exercise's own name or an existing alias.
5. **No alias that the index already matches** (see the three consequences
   above). Every alias must earn its place.
6. New rows use only the closed vocabularies above, take the modal
   `region`/`category`/`family` and the union of `primary_muscles`,
   `secondary_muscles`, `equipment` and `environment` of their variants, and
   set `attribution` to
   `Generic variant compiled by Fit Numbers from the entries above.`
   Do not copy a data source's attribution onto a row you synthesised.

## Output format

A single JSON document, nothing else:

```json
{
  "aliases": [
    { "id": 149, "add": ["bp", "flat bench"], "why": "gym shorthand" }
  ],
  "new_rows": [
    {
      "id": 2306,
      "code": "HRK-2306",
      "name": "Romanian Deadlift",
      "alt_names": "RDL|romen deadlift",
      "category": "Strength",
      "region": "Upper legs",
      "equip_class": "Free weights",
      "primary_muscles": "Hamstrings|Glutes",
      "secondary_muscles": "Lower back",
      "equipment": "Barbell|Dumbbell",
      "environment": "Usually gym",
      "family": "Hip dominant / hinge",
      "attribution": "Generic variant compiled by Fit Numbers from the entries above.",
      "variant_ids": [161, 812],
      "why": "two existing equipment variants, universally known by this name"
    }
  ]
}
```

`variant_ids` must list the existing rows a new generic row was derived from —
if you cannot name at least two, it must be an alias instead.

## Check your own work before answering

State the result of each of these in a short block after the JSON:

1. Every `id` in `aliases` exists in 1–2305.
2. Every new `id` is ≥ 2306, contiguous, and not already used.
3. No new `name` collides with an existing name, case-insensitively.
4. No alias is a prefix of, or identical to, a word already in that exercise's
   `name` or `alt_names`.
5. Every `new_rows` entry has ≥ 2 `variant_ids`.
6. Every `region` and `equip_class` is from the closed lists.

If you are unsure whether something is already findable, say so rather than
guessing — a wrong alias is worse than a missing one, because it puts an
unrelated exercise in front of someone mid-workout.
