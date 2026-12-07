# 03: «Анализ места» window
**Status:** done
**Blocked by:** 01, 02, 04
**Owns files:** Sources/WinEx/SpaceAnalysisWindowController.swift
## What to build
`SpaceAnalysisWindowController.show(for: URL)` (focuses an existing window for the same root, decision 1). Layout: top bar with Back/Forward (⌘[ ⌘]), up (⌘↑), clickable path chain; left list of the current node's children (checkbox, icon, name, share bar, size; «Прочее» expandable last row); right sunburst; bottom: status (scanning counter + «Остановить», or «сканировано N мин назад» + «Сканировать заново» ⌘R, network note), «Выбрано N · X» + «Просмотреть и удалить…». Volume root: grey sector + free space + Full Disk Access banner with button to settings when folders were denied (decision 8). Hover sync list↔rings; tooltip: name, path, size, item count, date, % of folder. Item menu: Открыть, Показать в WinEx, Показать содержимое (packages), Отметить/Снять отметку, Переместить в Корзину (⌘⌫) (decision 10). Space → Quick Look. Drag rows out as file URLs. Live updates from the scanner's watcher; marks of vanished items dropped. Error state with «Повторить»; empty folder state.
## Acceptance criteria
- [x] Window opens for a folder and a volume, scans live, navigates in/up/back/forward/path
- [x] Marks across folders; review/delete flow wired; tree updates after delete
- [x] Menu, Quick Look, tooltip, banner, cache/⌘R, live updates
- [x] swift build/test pass
## Worker notes
