# 04: ISO/CDR/IMG mounting
**Status:** review
**Blocked by:** 01
**Owns files:** Sources/WinEx/DiskImages.swift (new), Sources/WinEx/ExplorerWindowController.swift (opening path only), Sources/WinEx/AppDelegate.swift (open path only), Sources/WinEx/ContextMenus.swift («Подключить» item only), Tests/WinExTests/DiskImagesTests.swift (new), Sources/WinEx/Localization/English+DiskImages.swift
## What to build
Spec decision 11: double-click (or Open) on .iso/.cdr/.img in a window → `hdiutil attach -plist` in the background,
then navigate the same tab to the mounted volume; already mounted (`hdiutil info -plist` image-path match) → just go
there. From the desktop/elsewhere via AppDelegate.open → a WinEx window at the volume. Context menu «Подключить» for
those types. Failure → alert with hdiutil's message. DMG untouched (still opened by the system).
## Acceptance criteria
- [x] Plist parsing of attach/info output unit-tested (mount point, image path).
- [x] Opening an ISO made with `hdiutil makehybrid` (manual or test) lands in its volume; second open doesn't mount twice.
- [x] «Подключить» appears only for iso/cdr/img; DMG behaviour unchanged.
- [x] Tests added for the new behaviour; all verification commands pass
## Worker notes
- `DiskImages.swift`: `isMountable` (iso/cdr/img, any case; dmg is not), `mount(_:completion:)` runs
  `hdiutil info -plist` then, if the image isn't mounted, `hdiutil attach -plist` on a background queue; the
  completion gets the volume on the main actor, or nil after an NSAlert «Не удалось подключить «%@».» with
  hdiutil's stderr. `mountNow` is the blocking part (tested). Plist parsing: `attachedMountPoints`,
  `mountedImages`, `mountPoint(of:inInfo:)` (paths compared standardized + symlinks resolved).
  Attach is without `-nobrowse`, so the volume shows in the sidebar/desktop and «Извлечь» unmounts it.
- ExplorerWindowController.fileList(_:open:in:): after the ZIP branch, an image is mounted and the same
  call is repeated with the volume (so .current navigates the same tab, .newTab/.newWindow also work).
  AppDelegate.open: an image → mount → `showOrOpenWindow(at: volume)`.
- «Подключить образ»: right after «Открыть»-group items, only for a single iso/cdr/img. Its action is a small
  `DiskImages.MountMenuTarget` (kept alive as the item's representedObject) that calls the menu target's
  `openSelected` — so no change to the `FileMenuActions` protocol or its three conformers, and the item
  doesn't get «Открыть»'s ⌘↓ shortcut/icon from MenuStyle (it has the `opticaldiscdrive` symbol).
- Menu text is its own key «Подключить образ» → "Mount Image" (English+DiskImages.swift), so English
  doesn't show the SSH folders' "Connect" (review fix).
- Three new keys in English+DiskImages.swift. No in-progress indicator while hdiutil runs (an ISO mounts in
  about a second); not asked for.
- Tests (Tests/WinExTests/DiskImagesTests.swift, 6): extensions, attach/info plist parsing, a real
  makehybrid ISO mounted then found again (one volume, detached in defer), a broken .iso failing with a
  message, the menu item only for iso/cdr/img and calling openSelected. The two tests that run
  `hdiutil attach` (real ISO, broken image) only run with WINEX_MOUNT_TESTS=1 (a mounted volume would show
  on the user's desktop on every `swift test`); run once with it — both pass, nothing left mounted — and
  without it they are skipped. `swift build`, `swift test`
  (148 tests), `scripts/check-translations.py` all pass. No scenario added (task 10 owns scenarios).
