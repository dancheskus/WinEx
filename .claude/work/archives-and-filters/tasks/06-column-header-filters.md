# 06: Column header filters in Details view
**Status:** review
**Blocked by:** 03
**Owns files:** Sources/WinEx/FileListViewController.swift, Sources/WinEx/FileFilters.swift (UI-facing additions only), Tests/WinExTests/ (new test file if needed), Sources/WinEx/Localization/English+Filters.swift
## What to build
Spec decisions 12, 13: in Details view a «▾» appears on hovering a header cell (Name, Type, Size, date columns, Tags);
it opens a menu with checkboxes of the values present (plus checked ones), via the model from 03. Filtering happens in
`refilter` and so applies to every view of the folder; filtered header cells show a funnel mark; the status bar shows
«Фильтр: <columns> · Сбросить» (clickable reset). Empty result → «Нет элементов, соответствующих фильтру» with a reset
button. Filters reset when the tab navigates to another location (not on refresh / live updates).
## Acceptance criteria
- [x] Hover shows «▾» on filterable columns only; menu lists present values with checkboxes.
- [x] Filtering by Type and Size works in Details and stays applied after switching to icons.
- [x] Status bar indicator and reset; empty-result message; reset on leaving the folder.
- [x] Tests added for the new behaviour; all verification commands pass
## Worker notes
Done; nothing unfinished in scope. `swift build` clean (no new warnings), `swift test` 181 tests / 42 suites pass
(174 + 7 new in `Tests/WinExTests/ColumnFilterHeaderTests.swift`), `check-translations.py` 1168 texts, 0 missing, 0 unused.
Not tried in the running app (not allowed to launch WinEx); the header was rendered offscreen (light and dark, a
hovered «⌄», funnels, sort arrow on a filtered right-aligned «Размер» at its default 90 pt) and looked right.

New file `Sources/WinEx/ColumnFilterHeader.swift` (all the header/filter UI, so task 07 can work in the controller
without touching it):
- `extension FileFilters`: `summary` («Фильтр: Тип, Размер», header order; nil when unfiltered), `menuEntries(for:of:)`
  (value + checked), `static survive(from:to:)` (filters kept only when the new Location == the old one).
  Put here rather than in FileFilters.swift to keep 03's model file untouched.
- `ColumnFilterMenu.make(for:filters:items:toggle:reset:)`: checkmarked values (`MenuAction` closures), «Сбросить фильтр»
  when the column is filtered, a disabled «Нет значений» when empty. A click closes the menu (plain NSMenu, as all
  WinEx menus); Explorer keeps its dropdown open — custom-view checkboxes were not worth losing menu keyboard nav.
- `FileHeaderView` (moved here from FileListViewController.swift, still remembers the right-clicked column): tracks
  hover; the hovered filterable cell shows a soft rounded square with «chevron.down» at its right (the funnel in accent
  colour instead when that column is filtered); a filtered column shows the funnel (`line.3.horizontal.decrease`, accent)
  when not hovered too. A click on the «⌄» calls `onFilter` instead of sorting.
- `FilterHeaderCell`: a header cell that draws its title and sort arrow 20 pt short of the right edge, so the «⌄»
  never covers them (used for filterable columns only; «Папка» keeps the plain cell).
- `FilterStatusView`: the status bar's funnel + «Фильтр: …» + «·» + a «Сбросить» link (pointing-hand cursor).

`FileListViewController`: `private(set) var filters`; `refilter` sets `items = filters.filter(allItems)` (one `now`
per call inside `FileFilters.filter`) and redraws the header, so every view (details, icons, groups) shows the
filtered items and live updates/refresh keep the filter; `load()` resets it when the Location changes; the empty
state «Нет элементов, соответствующих фильтру» + «Сбросить фильтр» when the filter hides everything; the header's
right-click menu gets «Фильтр ▸» (same menu as the «⌄», keyboard/VoiceOver route) and «Сбросить все фильтры» while
filtered; `resetFilters()` is public for the status bar. Filter menus list `allItems` (the values present before
filtering) plus checked ones.

Outside "Owns files": `Sources/WinEx/ExplorerWindowController.swift` (+10 lines) — the status bar lives there, and
the spec wants a clickable «Сбросить» in it: a `FilterStatusView` after the status label, updated in
`fileList(_:didUpdateStatus:)` from `list.filters.summary`, its reset calls `fileList.resetFilters()`.

Behaviour notes: one FileListViewController serves all tabs of a window, so switching to another tab (a load of
another Location) also drops the filter, and coming back shows the folder unfiltered — consistent with "not
remembered". Column filters also work in search results / tags / Recents (they filter whatever the list shows); a new
search text is a new Location, so it starts unfiltered. The «⌄» area of a cell (right 22 pt) no longer starts a
column drag; the rest of the cell does.
