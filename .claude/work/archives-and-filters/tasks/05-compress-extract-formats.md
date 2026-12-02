# 05: Compress to / extract all formats
**Status:** review
**Blocked by:** 02, 04
**Owns files:** Sources/WinEx/FileCommands.swift, Sources/WinEx/ContextMenus.swift, Sources/WinEx/MainMenu.swift, Sources/WinEx/MenuStyle.swift, Sources/WinEx/DesktopController.swift, Sources/WinEx/DesktopPortal.swift, Sources/WinEx/CommandBarConfig.swift, Sources/WinEx/CommandBar.swift, Sources/WinEx/FileListViewController.swift (only the compress/extract action methods + their validation), Tests/WinExTests/ (new test file), Sources/WinEx/Localization/English+Archives.swift
## What to build
Spec decisions 8, 9: «Сжать» → submenu «Сжать в ▸ ZIP · 7z · TAR · TAR.GZ» in the context menu, File menu, command bar
«…», desktop and portals (ZIP keeps today's ditto/zip path; 7z via 7zz; tar/tar.gz via bsdtar; naming «имя.7z» /
«Архив.7z»; progress window and undo as today). «Распаковать» for every supported format and single .gz/.bz2/.xz
(today's naming rule), «Распаковать в…» with a folder picker. Encrypted archives ask for the password (dialog from
task 02's API or a simple NSAlert with a secure field here — keep it reusable for task 07). Replace `isZip` checks by
the format detection from 02. Double-click on archives still extracts at this stage (task 07 changes it).
## Acceptance criteria
- [x] All four compress formats produce archives that list correctly; undo removes them.
- [x] Extract works for zip, 7z, rar, tar, tgz, tbz2, txz, single gz; «Распаковать в…» extracts into the chosen folder.
- [x] Encrypted 7z/zip extraction asks for a password; wrong password asks again; cancel leaves nothing behind.
- [x] Menus show the new items in RU and EN.
- [x] Tests added for the new behaviour; all verification commands pass
## Worker notes
- API (all in Sources/WinEx/FileCommands.swift):
  - `CompressionFormat` (`.zip .sevenZip .tar .tarGzip`): `fileExtension`, `title` ("ZIP", "7z", "TAR", "TAR.GZ", not
    translated), `archiveName(for:format:)`, `archiveURL(for:format:in:)` (free name with the number before the whole
    extension: «Архив (2).tar.gz», not newItemURL's «Архив.tar (2).gz»), `menu(target:)` / `menuItem(target:)` (the
    «Сжать в ▸» submenu: items send `compress(_:)` with the format's rawValue as `representedObject`),
    `chosen(by: sender)` (format of the sender; ZIP for anything else, so the command-bar button still makes a ZIP).
  - `CompressionJob(items:into:format:sevenZip:)` — tool + arguments + progress marker + environment, pure (tested):
    ZIP as before (ditto for one item, /usr/bin/zip for several), 7z `7zz a -t7z -bd -bb1 -y -snl -sccUTF-8 -- archive names`,
    tar/tar.gz `bsdtar -c[z]vf archive -- names` ("@name" passed as "./@name", bsdtar would read it as an archive), UTF-8
    locale for both. nil for 7z without 7zz → alert «Не удалось сжать в «…»» with the tool-missing text.
  - `FileCommands.compress(_ urls:, as: CompressionFormat = .zip)` — progress window, undo, removal on failure as before.
  - `FileCommands.canExtract(url)` (replaces `isZip`: any `ArchiveFormat`, not a folder; zip-based documents excluded).
  - `FileCommands.extract(_ urls: [URL])` («Распаковать», each archive among them),
    `FileCommands.extract(_ urls:, askingForFolderIn: NSWindow?)` («Распаковать в…», NSOpenPanel as a sheet or a window),
    **`FileCommands.extract(_ archive: URL, to destination: URL? = nil, password: String? = nil, window: NSWindow? = nil)`**
    — the one task 07/09 call («Распаковать всё» with the password the user already gave; `to: nil` = next to the
    archive). Runs ArchiveEngine.shared.extract into a hidden `.winex-extract-…` folder in the destination, then places
    by today's rule (`placeExtracted`: one top-level item keeps its name, several/none → folder named
    `ArchiveFormat.baseName` of the archive, names via `FileOps.newItemURL`), `FileUndo.recordCreate` on the result.
    Progress window (total learnt from the engine's callback: new `ArchiveProgress.update(done:total:name:)`), ✕ cancels
    the task (the engine kills the tool; staging removed; no alert). Errors → alert «Не удалось распаковать «…»» with the
    ArchiveError text.
  - `FileCommands.extractPlacing(_:format:into:password:engine:progress:) async throws -> URL` and `placeExtracted` are
    nonisolated, window-free (tested).
- **Password prompt (reusable, for task 07):** `ArchivePassword` (@MainActor enum):
  - `ask(for archive: URL, wrong: Bool, in window: NSWindow? = nil, button: String = L("Открыть")) async -> String?` (also a
    completion-handler variant) — NSAlert with an NSSecureTextField, a sheet on `window` when it's visible, otherwise
    modal; «Неверный пароль. Попробуйте ещё раз.» when `wrong`; nil on «Отменить».
  - `retrying(_ password: String?, ask: (Bool) async -> String?, _ operation: (String?) async throws -> T) async throws -> (value: T, password: String?)?`
    — runs the operation, asks on `ArchiveError.needsPassword` (wrong: false) / `.wrongPassword` (wrong: true) and
    retries until it works; returns the value and the password that worked (task 07 keeps it for the tab), nil when the
    user cancels; other errors are thrown. Extraction uses `retrying(..., ask: { ArchivePassword.ask(for:wrong:in:) })`.
- Menus: context menu (windows, desktop, portals — all through FileContextMenu) has «Сжать в ▸» (replacing «Сжать «имя»» /
  «Сжать N объектов») and, when any selected item is an archive, «Распаковать» + «Распаковать в…». File menu: «Сжать в ▸»
  (target nil → responder chain) + «Распаковать» + «Распаковать в…». New `FileMenuActions.extractArchiveTo(_:)` implemented
  by FileListViewController, DesktopController, DesktopPortal; validation uses `canExtract`. MenuStyle: icon for
  `extractArchiveTo:` and the «Сжать в» submenu. Command bar: the bar button (if the user put it on the bar) keeps
  «Сжать в ZIP-файл» → ZIP; in «…» (and when the button overflows into «…») the item becomes «Сжать в ▸» — done in
  `CommandBar.moreMenuWithOverflow` (owned) so ExplorerWindowController's «…» builder isn't touched. CommandBarConfig unchanged.
- Files touched outside "Owns files" (why):
  - `ExplorerWindowController.swift` and `AppDelegate.swift`: one line each, `FileCommands.isZip` → `FileCommands.canExtract`
    in the double-click / open paths (the task asks to replace `isZip` checks; double-click still extracts, now every
    format, task 07 changes it).
  - `Localization/English.swift`: removed the 3 keys that became unused («Сжать», «Сжать «%@»», «Сжать %@ %@») —
    check-translations would report them otherwise.
  - `Tests/WinExTests/DiskImagesTests.swift`, `FileLogicTests.swift`: their fake FileMenuActions conformers got the new
    required `extractArchiveTo(_:)` (one line each).
  - FileListViewController.swift: only `compress(_:)`, `extractArchive(_:)`, new `extractArchiveTo(_:)` and their
    `validateMenuItem` case.
- Behaviour notes: tar keeps macOS's default (bsdtar stores extended attributes as `._` entries, like `tar` in Terminal).
  7z stores links as links (`-snl`). Double-clicking a .gz/.7z/.tar.* now extracts it with WinEx too (before: only ZIP;
  the others went to Archive Utility). `FileCommands.isZip` is gone. Plain ZIP extraction now also needs 7zz for the
  listing (engine design from task 02): `swift run` without helpers shows «Не найдена программа 7zz»; build.sh bundles it.
- Tests: Tests/WinExTests/CompressExtractTests.swift (15): names (incl. «Архив (2).tar.gz»), menu items → format, tools and
  arguments per format, canExtract, context menu items, placing rule, real round trips (compress with the job's tool →
  list with ArchiveEngine → extract with extractPlacing) for ZIP (one and several), 7z, TAR, TAR.GZ, one folder in each
  format keeps its name, tbz2 and tar.xz (made by bsdtar), single .gz, encrypted 7z (files and names) and encrypted zip:
  needsPassword / wrongPassword / nothing left behind / right password works; `ArchivePassword.retrying` with a fake asker.
- Not covered by automated tests (UI): the NSAlert/NSOpenPanel themselves, the progress window, ⌘Z after compress/extract
  (same `FileUndo.recordCreate` as before). RAR extraction goes through 7zz exactly like 7z but there's no RAR creator
  here, so no real .rar was extracted. Scenarios are task 10's.
- Verification: `swift build` clean (no new warnings), `swift test` 213 tests / 46 suites pass (198 + 15),
  `python3 scripts/check-translations.py` → 1173 texts, 0 missing, 0 unused. `./build.sh` not run (not asked; nothing in
  build.sh changed). No WinEx launched or quit.
