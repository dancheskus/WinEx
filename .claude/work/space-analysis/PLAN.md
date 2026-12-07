# Plan: Анализ места
Spec: ./SPEC.md
Base branch: main (working copy with the user's uncommitted changes — work happens here, sequentially, no worktrees; don't commit or revert the user's other changes)

## Verification commands
- `swift build`
- `swift test`
- `python3 scripts/check-translations.py` (missing English is allowed until task 06)
- `scripts/run-scenario.sh space` (from task 06)
- `./build.sh` via build-app skill (task 06)

## Baseline (failures that existed before we started)
None: 274 tests pass, translations 0 missing / 0 unused (2026-12-07).

## Waves
- Wave 1: 01 Scanner
- Wave 2: 02 Sunburst (← 01) · 04 Removal (← 01)
- Wave 3: 03 Window (← 01, 02, 04)
- Wave 4: 05 Entry points (← 03)
- Wave 5: 06 Scenario, translations, final build (← all)

## Tasks
| # | Title | Blocked by | Status | Branch / worker | Attempts |
|---|-------|-----------|--------|-----------------|----------|
| 01 | Scanner and tree model | — | done | here | 1 |
| 02 | Sunburst rings view | 01 | done | here | 1 |
| 04 | Removal: review → Trash → result | 01 | done | here | 1 |
| 03 | «Анализ места» window | 01, 02, 04 | done | here | 1 |
| 05 | Entry points | 03 | done | here | 1 |
| 06 | Scenario, translations, build | 01–05 | done | here | 1 |

## Log
- 2026-12-07: DrivesView bars now refresh every 2 s while shown (done before the plan, part of DoD).
- 01 done: SpaceTree.swift, SpaceScanner.swift, 12 tests in SpaceScannerTests pass; full build ok.
- 02 done: SpaceSunburstView.swift + 6 tests. 04 done: SpaceRemoval.swift (uses FileOperations .trash for one ⌘Z) + 2 tests.
- 03 done: SpaceAnalysisWindowController.swift; fixes found by the scenario: ⌘Z (windowWillReturnUndoManager), FSEvents /private/var mapping, packages not drawn inside, result title «В Корзине», banner over rings, root name.
- 05 done: context menus (list, empty space, sidebar, drives), «Файл» ⌥⌘A, command bar item (not in the default set); ContextMenuTests exempt the analysis target.
- 06 done: 53 English strings, check-translations 0/0; scenarios space and spaceperf pass; swift test 294 passed.
