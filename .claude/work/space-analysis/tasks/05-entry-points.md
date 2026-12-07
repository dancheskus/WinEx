# 05: Entry points
**Status:** done
**Blocked by:** 03
**Owns files:** Sources/WinEx/ContextMenus.swift, Sources/WinEx/FileListViewController.swift, Sources/WinEx/SidebarViewController.swift, Sources/WinEx/DrivesView.swift, Sources/WinEx/MainMenu.swift, Sources/WinEx/CommandBarConfig.swift, Sources/WinEx/CommandBar.swift, Sources/WinEx/ExplorerWindowController.swift, Sources/WinEx/MenuStyle.swift, Sources/WinEx/DesktopController.swift, Sources/WinEx/DesktopPortal.swift
## What to build
«Анализ места…» (decision 7) in: file context menu for a folder/package/volume, empty-space menu of a folder (current folder), sidebar item menu for folders/volumes, drive tile menu in «Этот компьютер», «Файл» main menu with a free shortcut (selected folder or current folder), command bar item (not in the default set). Hidden/disabled for Trash, tags, search, network, computer, devices, archives. Files changed carefully — SidebarViewController has the user's uncommitted edits.
## Acceptance criteria
- [x] All entry points open the window for the right URL; absent where not applicable
- [x] Command bar customizer lists the new button; default set unchanged (CommandBarConfigTests pass)
- [x] swift build/test pass
## Worker notes
