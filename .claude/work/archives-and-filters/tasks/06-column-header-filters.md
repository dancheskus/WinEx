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
Done; nothing unfinished in scope (attempt 2 after review: filters per tab, menu stays open). `swift build` clean (no
new warnings), `swift test` 183 tests / 42 suites pass (174 + 9 new in `Tests/WinExTests/ColumnFilterHeaderTests.swift`),
`check-translations.py` 1168 texts, 0 missing, 0 unused.
Not tried in the running app (not allowed to launch WinEx); the header was rendered offscreen (light and dark, a
hovered «⌄», funnels, sort arrow on a filtered right-aligned «Размер» at its default 90 pt) and looked right. The
checkbox menu lines could not be rendered offscreen (cacheDisplay draws modern checkboxes blank), so their look and
the list refreshing behind an open menu are untested by eye — worth a glance in the scenario of task 10.

New file `Sources/WinEx/ColumnFilterHeader.swift` (all the header/filter UI, so task 07 can work in the controller
without touching it):
- `extension FileFilters`: `summary` («Фильтр: Тип, Размер», header order; nil when unfiltered), `menuEntries(for:of:)`
  (value + checked), `static survive(from:to:)` (filters kept only when the new Location == the old one).
  Put here rather than in FileFilters.swift to keep 03's model file untouched.
- `ColumnFilterMenu.make(for:filters:items:toggle:reset:)`: one `FilterCheckboxView` line per value (an NSButton
  checkbox across the whole line, in a view-based NSMenuItem), so clicking checks/unchecks without closing the menu,
  as Explorer's dropdown; `toggle` runs at each click and the list refilters at once. Lines share the widest width
  and get a soft hover fill. The item's action (`FilterCheckboxView.flip`) lets Return on a highlighted line toggle
  it too. Then a separator and «Сбросить фильтр» (a plain item: closes the menu), enabled live once anything is
  checked. A disabled «Нет значений» when the column has no values.
- `FileHeaderView` (moved here from FileListViewController.swift, still remembers the right-clicked column): tracks
  hover; the hovered filterable cell shows a soft rounded square with «chevron.down» at its right (the funnel in accent
  colour instead when that column is filtered); a filtered column shows the funnel (`line.3.horizontal.decrease`, accent)
  when not hovered too. A click on the «⌄» calls `onFilter` instead of sorting.
- `FilterHeaderCell`: a header cell that draws its title and sort arrow 20 pt short of the right edge, so the «⌄»
  never covers them (used for filterable columns only; «Папка» keeps the plain cell).
- `FilterStatusView`: the status bar's funnel + «Фильтр: …» + «·» + a «Сбросить» link (pointing-hand cursor).

`FileListViewController`: `private(set) var filters`; `refilter` sets `items = filters.filter(allItems)` (one `now`
per call inside `FileFilters.filter`) and redraws the header, so every view (details, icons, groups) shows the
filtered items and live updates/refresh keep the filter; `load(_:select:filters:)` takes the tab's filters (nil:
kept for the same Location, reset otherwise); user changes are reported by the new delegate method
`fileList(_:didChangeFilters:)` (default empty implementation in a protocol extension). The empty state «Нет
элементов, соответствующих фильтру» + «Сбросить фильтр» when the filter hides everything; the header's right-click
menu gets «Фильтр ▸» (same menu as the «⌄», keyboard/VoiceOver route) and «Сбросить все фильтры» while filtered;
`resetFilters()` is public for the status bar. Filter menus list `allItems` (the values present before filtering)
plus checked ones.

Filters belong to the tab: `ExplorerTab.columnFilters` (new field, `Sources/WinEx/ExplorerTab.swift`), cleared in
`url`'s didSet whenever the tab's Location changes (navigate, Back/Forward, Up, a refined search), kept otherwise.
`ExplorerWindowController.showSelectedTab` loads the list with `tab.columnFilters`, and `fileList(_:didChangeFilters:)`
stores the list's filters into the selected tab (only if the list shows that tab's Location). So switching to another
tab and back keeps each tab's filter; going elsewhere within a tab (and Back) starts unfiltered. Tested:
`aTabKeepsItsFiltersUntilItGoesElsewhere`, `aListShownWithATabsFiltersAppliesThem`.

Outside "Owns files" (accepted in review): `Sources/WinEx/ExplorerWindowController.swift` — the status bar lives there
(a `FilterStatusView` after the status label, updated in `fileList(_:didUpdateStatus:)` from `list.filters.summary`,
its reset calls `fileList.resetFilters()`), plus the per-tab load/save above; `Sources/WinEx/ExplorerTab.swift` — the
`columnFilters` field (allowed by the coordinator; task 07 hadn't started).

Behaviour notes: column filters also work in search results / tags / Recents (they filter whatever the list shows); a
new search text is a new Location, so it starts unfiltered. The «⌄» area of a cell (right 22 pt) no longer starts a
column drag; the rest of the cell does.
