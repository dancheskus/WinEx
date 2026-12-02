# 09: Search filter buttons + «Распаковать всё»
**Status:** review
**Blocked by:** 03, 07
**Owns files:** Sources/WinEx/ExplorerWindowController.swift (search field + command bar wiring), Sources/WinEx/CommandBar.swift, Sources/WinEx/CommandBarConfig.swift, Sources/WinEx/CommandBarCustomizer.swift, Tests/WinExTests/ (new test file), Sources/WinEx/Localization/English+Filters.swift (also put «Распаковать всё» text here)
## What to build
Spec decisions 14, 9: while search results are shown, the command bar shows «Дата изменения ▾», «Тип ▾», «Размер ▾»;
their menus (presets mirroring the syntax values) set/replace the matching expression in the search field via the
helper from 03, re-running the search; the current value is checked. Inside an archive the command bar shows
«Распаковать всё» (extracts the archive next to it, via task 05's command). Neither appears elsewhere; the command bar
customizer is not affected (contextual buttons).
## Acceptance criteria
- [x] Buttons appear only in search results; choosing a value updates the field text and results; typed expressions are reflected as checked values.
- [x] «Распаковать всё» appears only inside an archive and works.
- [x] Tests added for the new behaviour; all verification commands pass
## Worker notes
Verification: `swift build` clean (no new warnings), `swift test` 250 tests / 49 suites pass (236 + 14 new in
`Tests/WinExTests/SearchFilterButtonsTests.swift`), `python3 scripts/check-translations.py` 1197 texts, 0 missing, 0 unused.
No WinEx launched; the real bar/menus were not looked at on screen (worth a look in task 10's scenarios).

Model (`Sources/WinEx/CommandBarConfig.swift`): `enum ContextualCommand` (`.dateFilter .kindFilter .sizeFilter .extractAll`),
separate from `BarCommand`, so the customizer and `CommandBarConfig.items` never see them (CommandBarCustomizer unchanged).
- `commands(for: Location?)`: `.search` → the three filters, `.archive` → `[.extractAll]`, elsewhere none.
- `filterKey` (SearchSyntax.Key), `isMenu`, `title`, `symbol` (calendar, doc.text, ruler, archivebox).
- `choices: [Choice(title:value:)]`: «Любая» (date) / «Любой» (kind, size) with value nil first, then
  `DatePreset.allCases` («Сегодня», «Вчера», «На этой неделе», «В этом месяце», «В этом году»), `Kind.allCases`
  (plural group names as «Группировать по ▸ Тип»: «Папки», «Изображения», «PDF-документы», «Тексты»…),
  `SizeGroup.allCases` (the size group titles grouping already uses). Value = the preset's `.text` (UI language).
- `isChecked(_:in:)`: every valid expression of the key in the text (the same key twice = either, both checked; a
  comma kind list checks each kind), compared by meaning (`DatePreset.named` etc.), so `date:today` / `kind:images` /
  `size:big` typed in either language check the right value; «Любой» is checked when there's no valid expression;
  a value no menu item stands for (`size:>10MB`, `date:2026-11`) checks nothing.
- `text(choosing:in:)` = `SearchSyntax.setting(key, to: choice.value, in:)` (replaces any alias, «Любой» removes).

Bar (`CommandBar.swift`): `contextualCommands` (set by the window), `contextualMenuProvider`, `contextualAction`,
`contextualButtons`; `CommandButton.contextual`. They sit after the user's items behind their own divider, in the
same stack but outside `itemViews`/`items`, so drag-arranging, «Убрать с панели» and ⌘-drag ignore them; hidden
while arranging. Overflow: the user's commands go into «…» first (from the right), then the contextual ones; in «…»
a filter is a submenu with its values, «Распаковать всё» an item that sends the action.

Window (`ExplorerWindowController.swift`): `updateCommandBarShown()` (run by `showSelectedTab`) sets
`contextualCommands` from the tab's location. `searchFilterMenu(_:)` builds the menu from the search field's text
(«Любой», separator, values; checkmarks); `chooseSearchFilter(_:)` writes the new text into the field and calls
`search(for:)` at once (refines the results tab in place; choosing «Любой» on a filter-only search empties the text
and goes back to the folder, as clearing the field does). `extractWholeArchive(_:)`:
`FileCommands.extract(archive, password: (fileList.archiveBrowser ?? ArchiveBrowser.existing(for:))?.password,
window:)` — next to the archive; an unknown password is asked by task 05's retrying prompt.
`canPerform`: inside an archive `.copy` and `.quickLook` are no longer refused (task 08 makes them work); the rest
stays read-only.

English (English+Filters.swift): «Любая», «Любой» → Any; «На этой неделе», «В этом месяце», «В этом году»,
«Тексты», «Распаковать всё» → Extract All. Other titles reuse existing keys.

Nothing unfinished. Only owned files touched.
