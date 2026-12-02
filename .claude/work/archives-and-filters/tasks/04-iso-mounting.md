# 04: ISO/CDR/IMG mounting
**Status:** todo
**Blocked by:** 01
**Owns files:** Sources/WinEx/DiskImages.swift (new), Sources/WinEx/ExplorerWindowController.swift (opening path only), Sources/WinEx/AppDelegate.swift (open path only), Sources/WinEx/ContextMenus.swift («Подключить» item only), Tests/WinExTests/DiskImagesTests.swift (new), Sources/WinEx/Localization/English+DiskImages.swift
## What to build
Spec decision 11: double-click (or Open) on .iso/.cdr/.img in a window → `hdiutil attach -plist` in the background,
then navigate the same tab to the mounted volume; already mounted (`hdiutil info -plist` image-path match) → just go
there. From the desktop/elsewhere via AppDelegate.open → a WinEx window at the volume. Context menu «Подключить» for
those types. Failure → alert with hdiutil's message. DMG untouched (still opened by the system).
## Acceptance criteria
- [ ] Plist parsing of attach/info output unit-tested (mount point, image path).
- [ ] Opening an ISO made with `hdiutil makehybrid` (manual or test) lands in its volume; second open doesn't mount twice.
- [ ] «Подключить» appears only for iso/cdr/img; DMG behaviour unchanged.
- [ ] Tests added for the new behaviour; all verification commands pass
## Worker notes
