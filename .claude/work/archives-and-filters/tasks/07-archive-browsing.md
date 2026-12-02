# 07: Archive as folder: browsing, read-only, password, setting
**Status:** todo
**Blocked by:** 04, 05, 06
**Owns files:** Sources/WinEx/Location.swift, Sources/WinEx/FileListViewController.swift, Sources/WinEx/ExplorerWindowController.swift, Sources/WinEx/ExplorerTab.swift, Sources/WinEx/BreadcrumbBar.swift, Sources/WinEx/AppDelegate.swift, Sources/WinEx/SettingsWindowController.swift, Sources/WinEx/SettingsPanes.swift, Sources/WinEx/ArchiveBrowser.swift (new), Tests/WinExTests/ (new test file), Sources/WinEx/Localization/English+Archives.swift
## What to build
Spec decisions 1, 2, 4, 6, 7 and the behaviour section:
- A new Location for "inside an archive" (archive URL + inner path) with a stable URL form for tabs/history/session.
- Double-click / Open on a browsable archive navigates into it (current tab; new tab / new window targets work);
  setting «Двойной щелчок по архиву: открыть как папку / распаковать» in Settings ▸ General (default open as folder).
- The listing (from 02, in the background) shown as items with icons by type, sizes, dates; nested folders; Back,
  Forward, Up (Up from the root → the archive's folder with the archive selected); breadcrumbs show … › file.zip › folder.
- Encrypted (incl. encrypted names): password prompt; kept in memory for that archive until no tab shows it; cancel → go back.
- Read-only: rename, delete, new folder/file, cut, paste, drop into are disabled; attempting a drop shows
  «Архив открыт только для чтения — распакуйте его, чтобы изменить». Search field disabled inside archives; column filters work.
- Broken/unsupported archive: message in the list area with «Открыть в другой программе…».
- The archive file changing on disk reloads the listing.
## Acceptance criteria
- [ ] zip/7z/rar/tar.gz open as folders with nested navigation, breadcrumbs, Back/Up as specified.
- [ ] Setting switches double-click to extraction.
- [ ] Encrypted archive password flow (right, wrong, cancel).
- [ ] Write operations unavailable; drop shows the explanation; zip-based documents still open in their apps.
- [ ] Location URL round-trip unit-tested.
- [ ] Tests added for the new behaviour; all verification commands pass
## Worker notes
