# 06: Scenario, translations, build
**Status:** done
**Blocked by:** 01, 02, 03, 04, 05
**Owns files:** Sources/WinEx/Localization/English.swift, Sources/WinEx/Debug/Scenarios.swift
## What to build
English translations of all new strings. Scenario `space`: temp folder tree, open the window, wait for scan, render window PNG, navigate in, mark + trash + undo. Run all verification commands, then build-app.
## Acceptance criteria
- [x] check-translations: 0 missing, 0 unused
- [x] scripts/run-scenario.sh space passes; PNG looks right
- [x] swift test passes; ./build.sh done and app relaunched
## Worker notes
