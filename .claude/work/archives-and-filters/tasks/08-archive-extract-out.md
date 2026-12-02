# 08: Out of the archive: copy, drag, open, Quick Look, desktop
**Status:** todo
**Blocked by:** 07
**Owns files:** Sources/WinEx/FileListViewController.swift, Sources/WinEx/ArchiveBrowser.swift, Sources/WinEx/FileClipboard.swift, Sources/WinEx/QuickLook.swift, Sources/WinEx/PreviewPane.swift, Sources/WinEx/AppDelegate.swift, Sources/WinEx/DesktopController.swift, Sources/WinEx/DesktopPortal.swift, Tests/WinExTests/ (new test file), Sources/WinEx/Localization/English+Archives.swift
## What to build
Spec decisions 5, 10 and the behaviour section:
- Opening a file inside an archive extracts it (on demand, to the cache) and opens it; folders navigate.
- Quick Look (Space) and the preview pane extract the needed file on demand.
- Copy (⌘C) then paste elsewhere, and drag out to Finder/WinEx windows/desktop/other apps (file promises), extract
  the items (folders recursively) with the usual progress window when slow; cancel leaves nothing behind.
- Cache is cleaned at quit (and stale entries at launch).
- Archives on the desktop and in portals open in a new WinEx window inside the archive.
## Acceptance criteria
- [ ] Open, Quick Look, preview pane work for files inside zip and 7z.
- [ ] ⌘C/⌘V and drag-out produce the right files; cancel cleans up.
- [ ] Cache removed at quit; desktop/portal double-click opens a window in the archive.
- [ ] Tests added for the new behaviour; all verification commands pass
## Worker notes
