# 07: Archive as folder: browsing, read-only, password, setting
**Status:** review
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
- [x] zip/7z/rar/tar.gz open as folders with nested navigation, breadcrumbs, Back/Up as specified.
- [x] Setting switches double-click to extraction.
- [x] Encrypted archive password flow (right, wrong, cancel).
- [x] Write operations unavailable; drop shows the explanation; zip-based documents still open in their apps.
- [x] Location URL round-trip unit-tested.
- [x] Tests added for the new behaviour; all verification commands pass
## Worker notes
Verification: `swift build` clean (no new warnings), `swift test` 236 tests / 48 suites pass (222 + 14 new in
`Tests/WinExTests/ArchiveBrowsingTests.swift`), `python3 scripts/check-translations.py` 1190 texts, 0 missing, 0 unused.
Not tried in the running app (no WinEx launched): the password sheet, drops, the settings popup and the breadcrumbs'
look are checked by code/tests only — worth a look in task 10's scenarios. The list itself was tested headless
(a real tar.gz made with bsdtar: top level, a subfolder with a selected item, a missing path, a damaged archive,
read-only menu validation). zip/7z/rar listing goes through task 02's engine (7zz), so in `swift test` without 7zz
only tar.gz is exercised end to end.

**Location / URL** (`Sources/WinEx/ArchiveBrowser.swift`, `Location.swift`):
- `Location.archive(URL, path: String)` (archive file, inner folder path, "" = top). `Location.isArchive`.
  `directory` is nil (so nothing treats it as a folder on disk); title = the folder's (or archive's) name; address =
  `/…/file.zip/dir/sub`; icon = archive's icon at its top, folder icon inside.
- `ArchivePlace(archive:path:)` / `ArchivePlace(url:)` / `.url`: `x-winex-archive://archive/<inner path>?file=<archive path>`
  (query percent-encoded by hand, ASCII-only, so &, =, #, +, %, Cyrillic round-trip — tested). Never a file URL; the
  URL's last component is the entry's own name. `.parent`, `.child(_:)`, `.name`, `.addressText`, `.up` (Up/reveal:
  parent folder in the archive selecting this one, or from the top the archive's folder selecting the archive),
  `ArchivePlace.typed(path)` (address bar: `/…/a.zip/dir` goes into the archive).
- **Every item inside an archive has `url == ArchivePlace(archive:, path: entry.path).url`** — task 08 gets the entry
  with `ArchivePlace(url: item.url)` and `ArchiveBrowser.existing(for: place.archive)?.index?.entry(at: place.path)`.

**ArchiveBrowser** (`@MainActor`, one per archive file, `ArchiveBrowser.browser(for:)` / `.existing(for:)`):
- `index: ArchiveIndex?`, `password: String?` (memory only), `archive`, `format`, `engine`.
- `load(in: window, completion: (Outcome) -> Void)` — `.loaded(index)` / `.cancelled` / `.failed(error)`; cached
  while the archive's size+date are unchanged; uses `ArchivePassword.retrying` + `.ask` (task 05) — the password is
  asked only when the listing needs it (encrypted names: RAR5/7z header encryption); wrong → asked again; cancel →
  the list calls the new delegate method `fileList(_:didCancelArchive:)` and ExplorerWindowController goes Back (or,
  with no history, to the archive's folder with the archive selected).
- **Hooks for task 08:** `withPassword(in: window) { password in try await engine.extract(...) }` (asks while
  needed/wrong — e.g. files encrypted but names not — and keeps the password that worked); `openFile(at: path, in:)`
  is called by ExplorerWindowController when a FILE inside the archive is opened (double-click, «Открыть», nested
  archives too) — today it only beeps; replace its body. Quick Look, copy (⌘C), drag-out, «Копировать путь»,
  properties are disabled inside archives today: see `FileListViewController.archiveUnavailable` (remove `copy`,
  `quickLook` there), `refusedInArchive(explain: false)` guards at the top of `copy(_:)`/`quickLook(_:)`, the `isInArchive`
  checks in `tableView(_:pasteboardWriterForRow:)` and `collectionView.draggingItems`, and `canPerform` in
  ExplorerWindowController (`.copy`, `.quickLook`). Thumbnails are skipped for non-file URLs in `image(for:)`.
- `keepOnly(_ archivePaths)` / `archives(shownBy: urls)`: ExplorerWindowController.`forgetUnshownArchives()` runs after
  every tab change, tab close and window close, so an archive's listing and password are dropped once no tab of any
  window shows it (Back into it later reads it and asks again).
- `ArchiveBrowser.canBrowse(url)` (file URL, browsable format, not a directory), `opensAsFolder(url[, setting:])`,
  `item(for:in:)` / `items(in:of:archive:)` (entries → `FileItem`: name, icon by UTType of the extension — one image per
  type, no previews, kind = `UTType.localizedDescription`, size for files, date), `readOnlyMessage`,
  `explainReadOnly(in:)`, `openInOtherApp(archive)` («Открыть в другой программе…»: an app picked in an open panel).
- `ArchiveFileWatcher` (in the same file): DispatchSource on the archive file (write/extend/delete/rename/attrib,
  re-armed after each event so a replaced file keeps being watched); the list reloads, and the browser re-reads only
  if size/date changed.
- **Task 09:** «Распаковать всё» can use `fileList.archiveBrowser` (archive + `password`) and
  `FileCommands.extract(browser.archive, password: browser.password, window:)`; `fileList.isInArchive` says when to show it.

**Setting** — `ArchiveDoubleClick` (`.openAsFolder` default / `.extract`), `Settings.archiveDoubleClick` (key
`archiveDoubleClick` in AppDefaults.store, so settings backup/reset includes it automatically), popup «Двойной щелчок
по архиву:» in Settings ▸ Основные under «Файлы:» (SettingsWindowController; SettingsPanes not needed). Double-click /
«Открыть» on a browsable archive in a window navigates into it; «Открыть в новой вкладке/окне» always browses (even
with «распаковать»); with «распаковать», double-click extracts as before. Single .gz/.bz2/.xz and zip-based
documents are unchanged (extract / their app).

**List (FileListViewController):** `.archive` in `load`: background listing with «Загрузка…»; error state «Не удалось
открыть архив» + detail + «Открыть в другой программе…» (status «Не удалось открыть архив: …»); missing path →
«В архиве нет «…»»; a path that's a file shows its folder with it selected. `isInArchive`, `archiveBrowser`
(public). Read-only: menu validation (`archiveUnavailable`), guards in the command methods (writes show the
read-only alert, others beep), small context menu (Открыть, + new tab/window for folders; background: view/sort/
group/refresh only), drops onto the list (table and icon views) are accepted only to show the read-only alert.
Column filters/sort/group work on the entries. Selection size comes from the listing. `canCreateItems` is false
(directory nil). Search field and its magnifier are disabled inside archives (placeholder «Поиск в архиве
недоступен»; ⌘F beeps). Breadcrumbs: «… › Загрузки › file.zip › dir», the «›» after archive steps lists the
archive's subfolders from the listing.

**AppDelegate.open** (desktop / portals / other apps): a browsable archive opens in a WinEx window inside the archive
(when the setting says so; else extracted as before); `showOrOpenWindow` finds a tab already showing that archive
place. So task 08's "desktop/portal double-click opens a window in the archive" works already through this path —
08 only needs to check it.

**Files touched outside "Owns files" (why):**
- `Sources/WinEx/Utilities.swift`: `FileItem.init(virtual:…)` got optional `isFolder`, `modified`, `size` (defaults
  as before) — archive entries are FileItems without files on disk.
- `Sources/WinEx/FileGridView.swift`: `FileCollectionView.refusedDrop` / `onRefusedDrop` hooks (icon views'
  drops are handled there; the drop onto an archive shows the explanation).
- `Sources/WinEx/InlineVideo.swift`: `isVideo` and `ItemInfo.text` skip non-file URLs (an archive's item
  `x-winex-archive://archive/docs` has url.path "/docs": the icon view's item info would have counted a real folder
  on disk, a video would have tried to play).

Behaviour notes / not done: encrypted files with readable names open without a password (it's asked when they're
extracted — task 08 via `withPassword`). No place bar or lock badge for encrypted entries. Opening a file inside the
archive beeps until task 08.
