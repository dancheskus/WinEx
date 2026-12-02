# Plan: Archives as folders, disk images, column and search filters
Spec: ./SPEC.md
Base branch: feature/archives-and-filters (from main @ 6ae8103; nothing merged into main)

## Verification commands
```sh
swift build
swift test
python3 scripts/check-translations.py
./build.sh            # release build, incl. bundling/signing 7zz (from task 02 on)
scripts/run-scenario.sh <name>   # debug scenarios (task 10 adds the new ones)
```

## Baseline (failures that existed before we started)
None. On main @ 6ae8103: `swift build` clean (only Swift 6 concurrency warnings), `swift test` 139 tests in 36 suites pass,
`check-translations.py` → 1131 texts, 0 missing, 0 unused.

## Conventions for every task
- UI texts are Russian in `L("…")`; English goes to the task's part file, never to `English.swift`:
  archives → `Localization/English+Archives.swift`, filters/search → `English+Filters.swift`, ISO → `English+DiskImages.swift`.
- Tests: Swift Testing in `Tests/WinExTests/` (new files per task). Don't touch `Sources/WinEx/Debug/` (task 10 owns scenarios).
- Never kill or drive the user's running WinEx; no force unwraps.

## Waves
```
Wave 1:            01 Translations split (prefactor)
Wave 2 (parallel): 02 Archive engine · 03 Filter model + search syntax · 04 ISO mounting
Wave 3 (parallel): 05 Compress/extract all formats (← 02, 04) · 06 Column header filters (← 03)
Wave 4:            07 Archive as folder: browsing, password, setting (← 04, 05, 06)
Wave 5 (parallel): 08 Out of the archive: copy, drag, open, Quick Look, desktop (← 07) · 09 Search filter buttons + «Распаковать всё» (← 03, 07)
Wave 6:            10 Scenarios, README, final check (← all)
```

## Tasks
| # | Title | Blocked by | Status | Branch / worker | Attempts |
|---|-------|-----------|--------|-----------------|----------|
| 01 | Translations split into part files | — | done | worktree-agent-ae697e69804232efb @ a1212a5 | 1 |
| 02 | Archive engine (7zz, bsdtar, formats, listing, extract, passwords) | 01 | done | worktree-agent-a0f9b73502ec100c1 @ 67bdec7 | 1 |
| 03 | Filter model + search syntax + search filtering | 01 | done | worktree-agent-ac82037bc6ddeabbb @ ef31fda | 1 |
| 04 | ISO/CDR/IMG mounting | 01 | done | worktree-agent-af1ce2e5aaa3eb334 @ 8c58be2 | 2 |
| 05 | Compress to / extract all formats | 02, 04 | done | worktree-agent-a98e8db4864967cd1 @ 88b2a38 | 1 |
| 06 | Column header filters in Details view | 03 | done | worktree-agent-a8f3151710f03f58b @ 8cc70fe | 2 |
| 07 | Archive as folder: browsing, read-only, password, setting | 04, 05, 06 | done | worktree-agent-ae23f4a75ae2d5374 @ 120563e | 1 |
| 08 | Out of the archive: copy, drag, open, Quick Look, desktop | 07 | done | worktree-agent-a8e0cb2d222eae88d @ 77fe0e0 | 1 |
| 09 | Search filter buttons + «Распаковать всё» | 03, 07 | done | worktree-agent-abc9b8cbffe3c46fb @ c8b82fe | 1 |
| 10 | Scenarios, README, final check | 01–09 | done | worktree-agent-afadc01a3d70c5ceb @ c8ff1b1 | 1 |

## Log
- Plan written; baseline recorded.
- Wave 1: dispatched 01.
- 01 verified (diff reviewed, build/142 tests/translations clean), merged ff into feature branch. Note for workers: one key per line in English part files.
- Wave 2: dispatched 02, 03, 04.
- 04 attempt 1 (fdfcd06): logic OK; sent back: menu key «Подключить» collides with SSH «Connect» → «Подключить образ»; real-mount tests must be opt-in (WINEX_MOUNT_TESTS=1).
- 04 attempt 2 (8c58be2) verified and merged; merged result: build OK, 148 tests, translations 1134/0/0.
- 03 verified (diff reviewed, API documented in its Worker notes) and merged; merged: 174 tests, translations 1161/0/0.
- Wave 3: dispatched 06 (05 waits for 02).
- 02 verified (diff/API reviewed; deviation: single .gz/.bz2/.xz via 7zz — bsdtar can't read raw compressed files) and merged; merged: 198 tests, translations 1168/0/0.
- Wave 3: dispatched 05.
- 06 attempt 1 (36344a7): sent back — filters reset on tab switch (must be per tab); menu closes on each toggle (must stay open like Explorer).
- 06 attempt 2 (8cc70fe): per-tab filters (ExplorerTab.columnFilters), menu stays open (checkbox view rows); merged; merged: 207 tests, translations 1175/0/0. Visual check of menu rows left for task 10.
- 05 verified (notes/API reviewed; isZip → canExtract, so double-click now extracts every format until 07) and merged cleanly with 06; merged: 222 tests, translations 1180/0/0.
- Wave 4: dispatched 07.
- 07 verified (diff reviewed: ArchivePlace URL, opening paths, read-only gating, search disabled, password lifetime) and merged; merged: 236 tests, translations 1190/0/0. Desktop/portal open-in-window already done by 07 (AppDelegate.open).
- Wave 5: dispatched 08 and 09. Ownership tweak: canPerform's .copy/.quickLook in ExplorerWindowController re-enabled by 09 (owns that file), not 08.
- 08 and 09 stopped by the API rate limit mid-work; resumed both agents after the reset (same worktrees).
- 09 verified (notes reviewed: ContextualCommand separate from BarCommand, checked-by-meaning, overflow, canPerform copy/quickLook re-enabled) and merged; merged: 250 tests, translations 1197/0/0.
- 08 verified and merged (deviation: cache per session-<pid>, removeSession at quit; known limits: paste into other apps extracts synchronously on the main thread, name clashes get «(2)»); merged: 259 tests, translations 1203/0/0.
- Wave 6: dispatched 10.
- 10 verified and merged (fixed by worker: preview placeholder layout, AppleDouble «._x» hidden in archives). Integration gate: «Тексты» → «Текст» in search Type menu; scenario send() falls back to the scenario window when WinEx isn't frontmost (archives/iso failed on that only). Final: build OK, 261 tests, translations 1202/0/0, scenarios archives/iso/filters pass, /Volumes clean.
