# 06: Column header filters in Details view
**Status:** todo
**Blocked by:** 03
**Owns files:** Sources/WinEx/FileListViewController.swift, Sources/WinEx/FileFilters.swift (UI-facing additions only), Tests/WinExTests/ (new test file if needed), Sources/WinEx/Localization/English+Filters.swift
## What to build
Spec decisions 12, 13: in Details view a «▾» appears on hovering a header cell (Name, Type, Size, date columns, Tags);
it opens a menu with checkboxes of the values present (plus checked ones), via the model from 03. Filtering happens in
`refilter` and so applies to every view of the folder; filtered header cells show a funnel mark; the status bar shows
«Фильтр: <columns> · Сбросить» (clickable reset). Empty result → «Нет элементов, соответствующих фильтру» with a reset
button. Filters reset when the tab navigates to another location (not on refresh / live updates).
## Acceptance criteria
- [ ] Hover shows «▾» on filterable columns only; menu lists present values with checkboxes.
- [ ] Filtering by Type and Size works in Details and stays applied after switching to icons.
- [ ] Status bar indicator and reset; empty-result message; reset on leaving the folder.
- [ ] Tests added for the new behaviour; all verification commands pass
## Worker notes
