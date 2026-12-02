# 01: Translations split into part files
**Status:** todo
**Blocked by:** None
**Owns files:** Sources/WinEx/Localization/Localization.swift, Sources/WinEx/Localization/English.swift (only if needed for the merge), Sources/WinEx/Localization/English+Archives.swift (new), Sources/WinEx/Localization/English+Filters.swift (new), Sources/WinEx/Localization/English+DiskImages.swift (new), scripts/check-translations.py
## What to build
A prefactor so parallel tasks don't all edit `English.swift`: three empty part dictionaries
(`extension English { static let archives / filters / diskImages: [String: String] }`), merged into the lookup.
`check-translations.py` reads all `English*.swift` files, reports missing/unused across them and flags a key
present in two files (a duplicate key would crash in English).
## Acceptance criteria
- [ ] `L()` finds texts from any part file; behaviour unchanged for existing texts.
- [ ] `check-translations.py` reads all part files; still reports 0 missing / 0 unused; detects cross-file duplicates.
- [ ] A unit test that a key placed in a part dictionary is translated.
- [ ] Tests added for the new behaviour; all verification commands pass
## Worker notes
