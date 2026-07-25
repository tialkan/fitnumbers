# Fit Numbers

A workout program builder for iPhone and iPad. Build a training program, then
hand it to someone by letting them point their camera at a QR code. Everything
you create stays on your device.

<p align="center">
  <img src="docs/screenshots/01-home.png" width="24%" alt="Home screen">
  <img src="docs/screenshots/02-editor.png" width="24%" alt="Program editor">
  <img src="docs/screenshots/03-share.png" width="24%" alt="Share screen with QR code">
  <img src="docs/screenshots/04-import.png" width="24%" alt="Import screen">
</p>

---

## What it does

**Build a program.** Days or sections as blocks, exercises inside them, each with
optional sets, rep range, rest, RPE and tempo. Group exercises into supersets,
circuits or drop sets. Add a private note to any exercise — it shows under the
exercise and never leaves your phone.

**Share it as a code.** A whole program compresses into a short string:

```
FN1-043P6R72194JRENJ65DW3F9JJY8S3N95P59C343D58HG6CR71X1H9GZZZYXW1K7ZZY0WSQWC1H000SNEC6336DZGR2CME1F09G01AAR
```

Six exercises with full prescriptions is about 92 characters; names only, about
75. The alphabet is Crockford Base32, so `O`/`0` and `I`/`1` can't be confused
and the code survives being read aloud or retyped.

**Import it three ways.** Point the camera at someone's screen, pick a
screenshot they messaged you, or paste the text. All three feed the same
decoder.

---

## The exercise catalogue

**2,473 exercises** with **1,444 search aliases**, bundled as a 380 KB SQLite
file. No network call, ever.

The aliases are the point. You do not have to know the catalogue's wording:

| You type | You get |
|---|---|
| `bench press` | 58 of them — barbell, dumbbell, cable, Smith, band |
| `dumbell` (one b) | corrected; the most misspelled word in a gym |
| `Inclıne dumbell press` | 15 hits, despite a typo *and* a Turkish keyboard |
| `mekik` / `şınav` | Sit-Up / Push-Up |
| `yerden çekiş` | Deadlift |
| `RDL` / `OHP` / `BP` | Romanian Deadlift / Shoulder Press / Bench Press |
| `pullup` | Pull-Up, even though the index splits it as `pull` + `up` |

Two details that are easy to get wrong and are handled deliberately:

- Search is **prefix-based**, so a spelling "fix" can silently *narrow* results.
  `tricep` already matches `triceps` through the prefix; rewriting it would
  lose the exercises named with the singular. Corrections are only allowed when
  they cannot lose results, and a test enforces that.
- The Turkish dotless **`ı` is its own letter**, not an `i` with something
  removed, so it survives Unicode diacritic folding. It is mapped explicitly —
  without that, a Turkish keyboard finds nothing at all.

Exercise ids are permanent and contiguous. New entries are only ever appended,
so a code shared a year ago still resolves to the same movements.

The catalogue carries **names and aliases only** — no muscle maps, images or
descriptions. See [FIT_NUMBERS_DB.md](FIT_NUMBERS_DB.md).

---

## Design

Built for **iOS 26** with Liquid Glass: `GlassEffectContainer`, real
`.glassEffect` surfaces, and glass button styles.

The palette is **monochrome** — there is no accent colour. Hierarchy comes from
type weight, spacing and how much glass sits between the content and the
background. The one exception is destructive red, which is a safety signal
rather than decoration.

The backdrop is a **vector doodle field** drawn from SF Symbols on a `Canvas`
rather than a shipped image: sharp at any size, correct in light and dark, zero
bytes in the bundle, and seamless because the layout is computed. It also gives
the glass something worth refracting — glass over a flat fill barely reads as
glass at all.

The app is called Fit Numbers, so numerals are the identity: every figure uses
monospaced digits and animates by rolling rather than cross-fading.

---

## Privacy

Your programs, blocks, prescriptions and notes are stored on device with
SwiftData and are never uploaded. There is no account and no server.

Two things do reach outside the app, both stated plainly in Settings:

- **The camera**, only while the QR scanner is open. Frames are examined in
  memory; nothing is recorded or sent.
- **Google Mobile Ads**, which funds the app. It contacts Google's servers and
  receives device and ad-interaction data. Consent is requested before the SDK
  starts, and the form can be reopened from Settings.

`PrivacyInfo.xcprivacy` declares what the ad SDK collects rather than claiming
the app collects nothing.

---

## Running it

Requires **Xcode 26** and an iOS 26 simulator or device.

```bash
open "fit numbers/fit numbers.xcodeproj"
```

The Google Mobile Ads and User Messaging Platform packages resolve on first
build. Debug builds use Google's sample ad unit, so development traffic never
counts as an impression.

### Tests

```bash
xcodebuild test -project "fit numbers/fit numbers.xcodeproj" -scheme "fit numbers" -destination "platform=macOS,arch=arm64" CODE_SIGNING_ALLOWED=NO
```

45 Swift tests covering the share codec, catalogue invariants, search
behaviour and program ordering.

The wire format has a second, independent implementation in Python that acts
as a cross-check — if the two ever disagree about which codes are valid, CI
fails:

```bash
python3 Tools/test_sharecodec.py
python3 Tools/validate_fit_numbers_names_db.py
```

---

## Layout

```
fit numbers/fit numbers/
  Catalog/      FitNumbersDB access (an actor — SQLite never on the main thread)
  Programs/     SwiftData models, program editor, persistence
  Sharing/      FN1 codec, QR generation, scanning, import
  Picker/       Exercise search
  Common/       Design system and the doodle backdrop
  Ads/          Banner and consent flow (iOS only)
Tools/
  build_fit_numbers_names_db.py    builds the catalogue
  validate_fit_numbers_names_db.py structural + search QA
  sharecodec_ref.py                independent FN1 implementation
  test_sharecodec.py               round-trip, corruption, boundary tests
  PROMPT_search_aliases.md         prompt for extending search coverage
```

---

## The share format

`FN1-<crockford-base32(payload + crc16)>`

The payload is a canonical byte serialisation — varint exercise ids, packed
prescription fields, a bit-flag header — optionally raw-DEFLATEd when that is
smaller, then CRC-16 checked.

Decoding is bounds-checked throughout and never traps: unknown flags, trailing
bytes, out-of-range weekdays, absurd declared counts and non-canonical Base32
padding are all rejected with a typed error. Encoding refuses programs the
decoder would reject, so the app cannot hand out a code it would not accept
back.

Corruption testing flips characters at random across thousands of codes; every
altered code is either rejected or decodes identically. None has ever decoded
into a *different* program.

---

## Licensing

The app code is in this repository. The exercise catalogue is a separate
question: it is names and aliases only, and its own metadata records that
individual short exercise names are treated as common factual terminology while
**the compilation has not been through legal review**. Read
[FIT_NUMBERS_DB.md](FIT_NUMBERS_DB.md) before reusing the database.

---

<sub>Screenshots are from the iOS 26 simulator. The banner shows Google's
test creative because these are debug builds, and the import screen reports no
camera because simulators have none — on a device that pane is a live
viewfinder.</sub>
