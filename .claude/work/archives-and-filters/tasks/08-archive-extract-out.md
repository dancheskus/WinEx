# 08: Out of the archive: copy, drag, open, Quick Look, desktop
**Status:** review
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
- [x] Open, Quick Look, preview pane work for files inside zip and 7z. (code paths only; not tried in a running app — see notes)
- [x] ⌘C/⌘V and drag-out produce the right files; cancel cleans up.
- [x] Cache removed at quit; desktop/portal double-click opens a window in the archive.
- [x] Tests added for the new behaviour; all verification commands pass
## Worker notes
Verification: `swift build` clean (no new warnings in touched files), `swift test` 245 tests / 49 suites pass (236 + 9 new in
`Tests/WinExTests/ArchiveExtractOutTests.swift`), `python3 scripts/check-translations.py` 1196 texts, 0 missing, 0 unused.
No WinEx launched; nothing was tried in the running app (QL panel, preview pane, drags, progress window, password sheet are
checked by code review only — task 10's scenarios should cover: open a file in zip/7z, Space, ⌘C → ⌘V in another folder,
drag to the desktop, cancel the progress window). `./build.sh` not run (build.sh untouched).

**API (all in `Sources/WinEx/ArchiveBrowser.swift`)**
- Cache: `ArchiveCache.session` = `root/session-<pid>` (each WinEx its own part, so the scenario copy and the user's WinEx
  don't delete each other's opened files); `ArchiveCache.url(of: path, in: archive, root:)` (= `folder(for:in:)/<inner path>`),
  `folderStandIn(for:in:root:)` (empty folder for Quick Look of an archive's folder, under `<id>/.folders/`),
  `removeSession()` (AppDelegate.applicationWillTerminate), `removeStale(in:own:isRunning:)` (AppDelegate launch, on a background
  queue: removes session folders of pids no longer running and anything else not a session folder; keeps own + running ones).
  **Deviation:** quit calls `removeSession()` instead of `ArchiveCache.removeAll()` — removeAll would delete the files another
  running WinEx has open; the effect for a single WinEx is the same.
- `ArchiveBrowser`: `cached(path)`, `needsPassword(for:)`, `extractToCache(path, in:, asking:)` (de-duplicated per path; files
  made read-only 0444 — "opened read-only for the user's sake"), `extractToCacheShowingProgress`, `extractShowingProgress(headline:in:failure:job)`
  (one extraction at a time per archive so a password is asked once; ArchiveProgress window after 0.5 s, ✕ cancels → engine
  kills the tool, staging removed, no alert; password via `withPassword`; errors → alert), nonisolated cores
  `extract(_:of:format:intoCache:…)`, `extractItems(_ paths:of:format:into:…)` (paste: each item under its own name, a free
  «name (2)» when taken; hidden `.winex-extract-…` staging in the destination), `extractItem(_:of:format:to target:…)` (promise),
  `paste(_ items:into:window:)` (FileUndo.recordCreate per item), `fulfil(_ promise:to:)`, `dragWriter(for:window:)`.
- `openFile(at:in:)` now extracts and `NSWorkspace.open`s; an archive inside the archive (any browsable format, regardless of the
  double-click setting) opens as a folder in the same tab from its cached copy via
  `(window.windowController as? ExplorerWindowController)?.navigate(to:)` (no change to that file).
- `ArchivePromise` (NSFilePromiseProviderDelegate, shared): promises per dragged item (folders as `public.folder`); the write
  hops to the main actor and extracts with the progress window; an existing target name gets a free name instead of being replaced.
- `ArchiveClipboardItems` (Codable: archive path + inner paths, pasteboard type `dev.winex.archive-items`, on the first
  pasteboard item) + `ArchiveClipboardFiles` (NSPasteboardItemDataProvider): other apps (Finder) asking for `public.file-url`
  get all copied items extracted synchronously into `<cache>/<id>/clipboard-<uuid>/` (the pasting app waits). Encrypted items are
  given only if the password was already entered in this WinEx (no prompt from inside a pasteboard callback).
- `FileClipboard`: `copy(fromArchive:)`, `canPaste` checks the archive type first (so validation never triggers extraction),
  `paste(into:window:)` extracts archive items, `forgetArchiveItems()` clears our items from the pasteboard at quit (their cache
  files go, and AppKit would otherwise ask the provider for everything while quitting).
- `QuickLook.swift`: `ArchivePreviewItem` (title while extracting, then `previewItemURL` = cached file; the list refreshes the panel
  when ready). FileListViewController keeps them per URL (reset on every load), maps them back to the list icon for the zoom.
- PreviewPane: one archive item selected → name/kind/size/date placeholder with «Извлечение из архива…», extracted in the
  background after 150 ms (never asks for a password: encrypted without a known one shows «Нужен пароль архива»), then shown as a
  file without tags/«Свойства». Folders aren't extracted.
- FileListViewController: `copy`/`quickLook` removed from `archiveUnavailable` and their `refusedInArchive` guards; table
  `pasteboardWriterForRow` and `collectionView.draggingItems` use `dragWriter(for:)` (promise in archives); archive context
  menu gained «Быстрый просмотр» and «Копировать». Cut/paste/etc. stay disabled in archives.
- Desktop/portal double-click on an archive: verified it goes through `AppDelegate.open` → `showOrOpenWindow(at: ArchivePlace…)`
  (done by 07); DesktopController/DesktopPortal unchanged. Their ⌘V uses `FileClipboard.paste(into:)` so archive items paste there too
  (password alert app-modal, no window).

**Files touched outside "Owns files":** none. (`ExplorerWindowController.canPerform` `.copy`/`.quickLook` is 09's: until it's
merged the command bar's Copy/Quick Look buttons stay disabled inside archives; menu items, ⌘C, Space and the context menu work.)

**Known limits / not done:** paste conflicts get a free name («a (2).txt») rather than Explorer's replace/skip dialog; undo
registers one «Создание …» per pasted item; Finder-paste of encrypted entries without a password entered before yields nothing;
the pasteboard provider blocks WinEx's main thread while extracting for another app.
