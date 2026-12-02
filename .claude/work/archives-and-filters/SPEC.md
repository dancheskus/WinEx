# Archives as folders, disk images, column and search filters

## Problem
WinEx lacks four everyday Windows Explorer features:
- a ZIP can only be extracted whole (Explorer opens it like a folder);
- only ZIP is supported (Windows 11 opens 7z, RAR, tar, gz and compresses to 7z and tar);
- a double-clicked ISO is mounted by the system, but WinEx doesn't go into it;
- the Details view has no column filters, and search has no date/kind/size filters.

## Solution (from the user's perspective)
Part A — archives and ISO:
- Double-clicking an archive opens it like a folder in the same tab. Inside, files can be opened, viewed
  with Quick Look, copied and dragged out. Password-protected archives (RAR, 7z, ZIP) ask for the password.
- «Сжать в ▸ ZIP · 7z · TAR · TAR.GZ»; «Распаковать» and «Распаковать в…» work for every supported format.
- Double-clicking an ISO mounts it and opens its volume in the same tab.

Part B — filters:
- In the Details view each column header shows «▾» on hover. It opens checkboxes of values (types, size
  groups, date ranges, tags, name ranges). The folder shows only matching items, in every view.
- In search results the command bar offers «Дата изменения ▾», «Тип ▾», «Размер ▾». They write filter
  expressions (`kind:`, `ext:`, `size:`, `date:`, `created:`) into the search field; the same expressions
  can be typed by hand.

## Scope
### In
- Archive browsing (read-only) for zip, 7z, rar, tar, tar.gz/tgz, tar.bz2/tbz2, tar.xz/txz.
- Extraction of all those formats plus single-file .gz/.bz2/.xz; compression to ZIP, 7z, TAR, TAR.GZ.
- Passwords for encrypted RAR, 7z and ZIP (on open/extract).
- Bundled 7-Zip (`7zz`), built from source by a script.
- Mounting ISO/CDR/IMG by WinEx and opening the volume.
- Column header filters in the Details view; search filters (buttons + syntax).
- English translations for every new text.
### Out
- Writing into archives (adding, deleting, renaming inside) — possible later task.
- Creating RAR; creating password-protected archives; compression options (level, split volumes).
- Thumbnails of files inside archives.
- DMG handling changes (they stay with the system, so Finder shows their custom background).
- A calendar / arbitrary date range picker in column filters.
- Remembering column filters per folder.

## Decisions
1. Double-click on a supported archive opens it as a folder by default. Settings ▸ General gets a choice
   «Двойной щелчок по архиву: открыть как папку / распаковать». «Распаковать» stays in the menus.
2. Opened archives are read-only. Drop into an archive, delete, rename, new folder, cut, paste are
   unavailable (disabled or explained: «Архив открыт только для чтения — распакуйте его, чтобы изменить»).
3. Tools (single .gz/.bz2/.xz also via 7zz — bsdtar cannot read raw compressed files): bundled `7zz` (7-Zip, LGPL + unRAR licence; built from official source by a script like
   rclone's) for 7z, RAR and encrypted ZIP; system `bsdtar` for tar.* and single .gz/.bz2/.xz; `ditto`
   for plain ZIP extraction and ZIP compression (keeps Mac attributes), as today.
4. Passwords are asked when an encrypted archive is opened or extracted; kept in memory only, until the
   archive's tab/location is closed; never written to disk. A wrong password asks again.
5. Browsing reads only the archive's listing; items are extracted on demand (open, Quick Look, preview
   pane, drag out, copy) into a cache under `~/Library/Caches/WinEx/Archives`, removed at quit.
6. Items inside an archive show icons by type, no thumbnails.
7. Formats opened as folders: zip, 7z, rar, tar, tar.gz/tgz, tar.bz2/tbz2, tar.xz/txz. Single .gz/.bz2/.xz
   are extracted on double-click. Zip-based documents/bundles (.ipa, .jar, .docx, .xlsx, .pptx, .xpi,
   .apk, .epub…) open with their apps as before.
8. «Сжать» becomes a submenu «Сжать в ▸ ZIP · 7z · TAR · TAR.GZ» in the context menu, the File menu, the
   command bar «…» and on the desktop/portals. ZIP naming stays as today; others use the same rule
   (one item → «имя.7z», several → «Архив.7z»).
9. «Распаковать» works for every supported format with today's rule (a single top-level item keeps its
   name, several go into a folder named after the archive). «Распаковать в…» asks for a folder. Inside an
   opened archive the command bar shows «Распаковать всё».
10. Archives on the desktop or in portals open in a new WinEx window.
11. ISO, CDR and IMG: WinEx mounts with `hdiutil attach` and opens the volume in the same tab; an image
    already mounted just opens its volume. Context menu gets «Подключить». Unmounting is the existing
    «Извлечь». DMG keeps the system's behaviour.
12. Column filters: «▾» on header hover in Details view; values combined with OR inside a column and AND
    across columns. Values: Name (A–H, I–P, Q–Z, 0–9, other), Type (types present in the folder), Size and
    every date column (the same groups as grouping uses), Tags (each tag + «Без тегов»).
13. A column filter applies in every view of the folder; the filtered header shows a funnel mark and the
    status bar shows «Фильтр: <columns> · Сбросить». It resets when the tab leaves the folder.
14. Search filters: in search results the command bar shows «Дата изменения ▾», «Тип ▾», «Размер ▾»;
    choosing a value writes/replaces the matching expression in the search field.
15. Search syntax (English and Russian keys): `kind:`/`тип:` (папка, документ, изображение, музыка, видео,
    архив, программа, pdf…), `ext:`/`расширение:` (with or without the dot), `size:`/`размер:` (group
    names, `>10MB`, `<1ГБ`, `10MB..1GB`), `date:`/`дата:` (сегодня, вчера, на этой неделе, в этом месяце,
    в этом году, `2026-11-01..2026-11-30`, `>2026-01-01`) for modification date, `created:`/`создан:`
    for creation date. Units KB/MB/GB and КБ/МБ/ГБ.
16. A search may consist of filters only (no words), e.g. `ext:pdf`. Filters work both with Spotlight and
    in the by-name walk of unindexed folders.

## Assumptions
- One spec, two independent parts (A: archives + ISO, B: filters) — can be built in parallel.
- On-demand extraction with a cache (decision 5), icons without thumbnails (6), the format list (7),
  the compression formats (8), extraction commands (9), desktop behaviour (10), column filter details
  (12, 13) were decided by Claude as the evident choices.
- Search filter expressions are stored as part of the search text, so the tab's `x-winex-search://`
  URL and recent searches keep them without a format change.

## Behaviour & edge cases
- Archive location: the address bar shows the path through the archive (… › Загрузки › file.zip › folder);
  Back/Forward/Up work; Up from the archive root goes to the archive's folder with the archive selected.
- Reading a large listing happens in the background with the usual loading state; a broken or unsupported
  archive shows an error message in the list area («Не удалось открыть архив: …»), with «Открыть в другой
  программе…».
- Encrypted with encrypted names (RAR5/7z header encryption): the password is needed even to list.
- Cancelling the password prompt goes back to where the user was.
- Dragging out / copying from an archive extracts the item (folders recursively) with the usual progress
  window when slow; cancel leaves nothing behind.
- Opening a file inside an archive extracts it to the cache and opens it read-only for the user's sake
  (changes don't go back into the archive).
- The archive file changing on disk while it's open: the listing is reloaded.
- Search inside an archive is not supported: the search field is disabled there (column filters work).
- ISO mount failure shows the hdiutil error. Mounting is idempotent.
- Column filters with values that disappear (files deleted) keep working; the menu lists only present
  values plus any checked ones.
- Empty result under filters: «Нет элементов, соответствующих фильтру» with «Сбросить фильтр».
- Search filter syntax errors (unknown key/value) are treated as plain words.

## Data / interfaces
- New Location kind for a place inside an archive (archive file URL + inner path), browsable like a folder.
- New setting: double-click on archive (open as folder / extract), default open as folder.
- `SearchRequest.text` carries the filter expressions; a parser turns text into words + filters.
- `Resources/7zz` built by `scripts/build-7zz.sh`; `build.sh` copies and signs it like rclone.

## Testing strategy
- `swift test`: search syntax parser (keys, Russian aliases, units, ranges, dates relative to a fixed now),
  column filter bucket matching, archive listing parsers for `7zz -slt` and `bsdtar -tv` output, format
  detection by extension (including zip-based exceptions).
- Scenarios (`scripts/run-scenario.sh`): an archive opened as a folder (zip, 7z, tar.gz, encrypted 7z
  with a known password created by the scenario), extract a single item, compress to each format,
  column filter on Type and Size, search with `ext:` and `size:`. ISO: create an ISO with
  `hdiutil makehybrid` in the scenario, open it, check the volume opens, eject.
- Prior art: existing scenarios `unzip`, `search`, `fileops`, `contextmenu`, `commandbar`.

## Definition of Done
- [ ] Double-clicking zip/7z/rar/tar(.gz/.bz2/.xz) opens it as a folder; nested folders, Back/Up, Quick Look,
      open, copy and drag out work; writing into it is not possible.
- [ ] Encrypted RAR/7z/ZIP ask for a password and open with the right one.
- [ ] Settings ▸ General can switch double-click back to extraction.
- [ ] «Сжать в ▸» creates working ZIP, 7z, TAR, TAR.GZ; «Распаковать» / «Распаковать в…» extract every supported
      format; undo works for created items as today.
- [ ] ISO/CDR/IMG open as their mounted volume in the same tab; DMG unchanged.
- [ ] Details headers offer filters for Name, Type, Size, date columns and Tags; filtering works in every view,
      is shown in the status bar and resets on leaving the folder.
- [ ] Search result command bar has Date modified / Type / Size buttons; typed `kind: ext: size: date: created:`
      (and Russian keys) filter results, also without words and in unindexed folders.
- [ ] `scripts/check-translations.py` reports no missing translations.
- [ ] README features section updated.
- [ ] All existing and new tests pass; `./build.sh` builds cleanly.

## Verification commands
```sh
swift build
swift test
./build.sh
scripts/check-translations.py
scripts/run-scenario.sh unzip
scripts/run-scenario.sh search
# plus the new scenarios added for archives, filters and ISO
```
