# 09: Search filter buttons + «Распаковать всё»
**Status:** todo
**Blocked by:** 03, 07
**Owns files:** Sources/WinEx/ExplorerWindowController.swift (search field + command bar wiring), Sources/WinEx/CommandBar.swift, Sources/WinEx/CommandBarConfig.swift, Sources/WinEx/CommandBarCustomizer.swift, Tests/WinExTests/ (new test file), Sources/WinEx/Localization/English+Filters.swift (also put «Распаковать всё» text here)
## What to build
Spec decisions 14, 9: while search results are shown, the command bar shows «Дата изменения ▾», «Тип ▾», «Размер ▾»;
their menus (presets mirroring the syntax values) set/replace the matching expression in the search field via the
helper from 03, re-running the search; the current value is checked. Inside an archive the command bar shows
«Распаковать всё» (extracts the archive next to it, via task 05's command). Neither appears elsewhere; the command bar
customizer is not affected (contextual buttons).
## Acceptance criteria
- [ ] Buttons appear only in search results; choosing a value updates the field text and results; typed expressions are reflected as checked values.
- [ ] «Распаковать всё» appears only inside an archive and works.
- [ ] Tests added for the new behaviour; all verification commands pass
## Worker notes
