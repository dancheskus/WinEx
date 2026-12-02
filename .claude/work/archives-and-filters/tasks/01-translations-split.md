# 01: Translations split into part files
**Status:** review
**Blocked by:** None
**Owns files:** Sources/WinEx/Localization/Localization.swift, Sources/WinEx/Localization/English.swift (only if needed for the merge), Sources/WinEx/Localization/English+Archives.swift (new), Sources/WinEx/Localization/English+Filters.swift (new), Sources/WinEx/Localization/English+DiskImages.swift (new), scripts/check-translations.py
## What to build
A prefactor so parallel tasks don't all edit `English.swift`: three empty part dictionaries
(`extension English { static let archives / filters / diskImages: [String: String] }`), merged into the lookup.
`check-translations.py` reads all `English*.swift` files, reports missing/unused across them and flags a key
present in two files (a duplicate key would crash in English).
## Acceptance criteria
- [x] `L()` finds texts from any part file; behaviour unchanged for existing texts.
- [x] `check-translations.py` reads all part files; still reports 0 missing / 0 unused; detects cross-file duplicates.
- [x] A unit test that a key placed in a part dictionary is translated.
- [x] Tests added for the new behaviour; all verification commands pass
## Worker notes
- `Localization.swift`: `English.all` = `English.merged([strings, archives, filters, diskImages])`; `L()` looks up
  `English.all`. `merged` keeps the first text for a key found twice (no crash at runtime; the script reports it).
- Part files `English+Archives.swift` / `English+Filters.swift` / `English+DiskImages.swift` with empty
  `archives` / `filters` / `diskImages`. Write one key per line (`"ключ": "text",`) — the script's key regex is
  line-based, as for English.swift.
- `check-translations.py` reads every `Localization/English*.swift`, excludes them from the code scan, prints
  `twice: <key> (fileA, fileB)` for a key in two files or twice in one, exit 1 then. Checked by hand with a
  temporary duplicate + unused key in English+Filters.swift (reported both; reverted).
- Tests: `Tests/WinExTests/LocalizationTests.swift` (3 tests: part key translated, duplicate keeps first,
  `English.all` holds every file's texts and its count equals the sum — no cross-file duplicates).
- English.swift untouched. Verification: `swift build` ok, `swift test` 142 tests / 37 suites pass,
  `check-translations.py` 1131 texts, 0 missing, 0 unused. Nothing unfinished.
