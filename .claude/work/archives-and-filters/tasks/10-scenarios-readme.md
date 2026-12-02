# 10: Scenarios, README, final check
**Status:** review
**Blocked by:** 01, 02, 03, 04, 05, 06, 07, 08, 09
**Owns files:** Sources/WinEx/Debug/, scripts/run-scenario.sh (if it lists scenarios), README.md
## What to build
- Debug scenarios: `archives` (zip/7z/tar.gz as folders, nested navigation, encrypted 7z with a password the scenario
  set, extract one item, compress to each format), `iso` (makehybrid → open → volume shown → eject), `filters`
  (column filter on Type and Size; search with `ext:` and `size:`). Existing `unzip` scenario updated for the new
  double-click behaviour.
- README: features section (archives, ISO, column filters, search filters, 7zz licence note, build-7zz.sh).
- Full run of every verification command; fix small integration issues or report them.
## Acceptance criteria
- [x] New scenarios pass; existing scenarios `unzip`, `search`, `fileops`, `contextmenu`, `commandbar` pass.
- [x] README updated; `check-translations.py` 0 missing / 0 unused, no duplicates.
- [x] Every Definition of Done item in SPEC.md is ticked or explicitly reported.
- [x] Tests added for the new behaviour; all verification commands pass
## Worker notes
Merged `feature/archives-and-filters` (8dec7e3) into the worktree first.

**Scenarios** (`Sources/WinEx/Debug/ArchiveScenarios.swift`, registered in `Scenarios.all`; a small `ScenarioFlow`
runs steps that wait for a condition instead of fixed delays; pictures are drawn in-process on the window background
colour, so white text in dark mode shows):
- `archives` — fixtures made in the scenario: a.zip (ditto), a.7z (bundled 7zz), a.tar.gz (bsdtar), secret.7z /
  secret2.7z (7zz `-mhe=on`, password «Пароль 7z»). Checks: double-click opens a.zip in the same tab (1 tab);
  breadcrumbs «… › sandbox › a.zip › docs»; search field disabled with «Поиск в архиве недоступен»; contextual
  «Распаковать всё»; read-only — bar cut/paste/rename/share/delete/new off, copy on; menu validation delete/rename/
  paste/new folder false, copy true; docs → Up (docs selected) → Up (folder, a.zip selected) → Back; Quick Look shows
  the extracted file (session cache, mode 444); preview pane placeholder «… — Извлечение из архива…» then the picture;
  ⌘C docs+notes.txt → ⌘V in another tab (folder recursively); the drag's file promise written (readme.txt); «Распаковать
  всё» → a/; 7z via a typed address `…/a.7z/docs/inner`; tar.gz in/Up; secret.7z: sheet, wrong password → «Неверный
  пароль…» → right one → listed, password kept; ⌘C/⌘V of an encrypted file in another tab without a second question;
  secret2.7z cancelled → back in the folder; «Сжать в ▸» ZIP/7z/TAR/TAR.GZ each read back with the engine
  (docs/inner/deep.txt inside each), ⌘Z removes the last; setting «распаковать» → double-click extracts («a (2)»);
  `FileCommands.extract(_:to:)` («Распаковать в…»'s work after the panel) into a chosen folder. All pass.
  Pictures: build/scenario-archives/ (breadcrumbs-zip, breadcrumbs-docs, commandbar-archive, password,
  password-wrong, preview-placeholder(-at-once), preview-extracted) — looked at, fine after the fixes below.
- `iso` — `hdiutil makehybrid` ISO (random volume name); «Подключить образ» in its context menu; double-click mounts
  and shows /Volumes/<name> in the same tab (icon view, docs + readme.txt); Back + double-click again → the same
  single volume; ejected with `Places.unmount` («Извлечь»). Detached always: cleanup step (`hdiutil detach -force`
  for every /Volumes/<name>*), plus a 45 s watchdog; «volumes left: []» checked; /Volumes clean after every run.
- `filters` — Type «⌄» opened by a mouse-down on the chevron: checkbox lines [Изображения, Текст, PDF-документы];
  ticking PDF then Изображения refilters the list behind the open menu, menu still open (didEndTracking not
  posted) — then closed; status «Фильтр: Тип · Сбросить»; Size «⌄» → AND across columns ([big.pdf]); large icons
  show 1; another tab unfiltered, back → still filtered; elsewhere + Back → unfiltered. Search: `ext:pdf` (filters
  only), `ext:pdf size:>1MB`, `расширение:txt`, `размер:<1KB тип:изображение` all give the right results (folder
  not indexed → the walk); contextual buttons [Дата изменения, Тип, Размер]; «Размер ▾» → «Средние» writes
  `размер:средние`, «Тип ▾» → `тип:изображение`, «Любой» removes `размер:`; leaving search → no contextual buttons.
  Pictures: build/scenario-filters/ (type-menu, type-menu-checked, size-menu, header-filtered(-2),
  statusbar-filtered, commandbar-search, search-*-menu*) — looked at: checkbox rows, funnels, status bar and the
  bar's buttons look right.
- `unzip` updated: double-click big.zip opens it as a folder (1500 files listed in big/), then with the setting
  «распаковать» double-click extracts with the progress window (photographed by capture-window.sh as before).

**Limits of the visual check:** this session has no Screen Recording permission (`screencapture` fails: «could not
create image from window»), so menus can't be photographed as the system draws them. Filter menus are drawn by
`menuPicture`: the real `FilterCheckboxView` lines moved for a moment into a window of their own (so their look is
real); plain menu items (search filter menus) are a text stand-in, i.e. only their contents/checkmarks were checked,
not the system menu's look. The real menus on screen still deserve one glance by the user.

**Bugs found and fixed (outside owned files):**
- `Sources/WinEx/PreviewPane.swift` (`layoutDocument`): the archive item placeholder (icon, name, kind,
  «Извлечение из архива…») was never laid out — `urls` is empty for it and layout returned early, so every label sat on
  top of each other in the pane's corner until the file was extracted (seen in preview-placeholder.png). Now it returns
  early only when nothing is shown (`urls.isEmpty && iconView.isHidden`).
- `Sources/WinEx/Archives.swift` (`ArchiveIndex`): «._name» AppleDouble files (a Mac's attributes, stored next to
  «name» by `ditto -c -k` without --sequesterRsrc and by tar on a Mac) were shown as items inside archives («._docs»,
  «._notes.txt»…). They're now left out when «name» is in the archive too (a lone «._x» stays). Test:
  `Tests/WinExTests/ArchiveAppleDoubleTests.swift` (2 tests).

**Verification:** `swift build` — clean (only the old Swift 6 warnings + similar ones in the new debug file);
`swift test` — 261 tests in 51 suites pass; `python3 scripts/check-translations.py` — 1203 texts, 0 missing, 0
unused; `APP=build/release-check/WinEx.app ./build.sh` (release; not build/WinEx.app) — builds, 7zz in Helpers,
`codesign --verify --deep` OK; scenarios: archives, iso, filters, unzip, search, fileops (run-scenario.sh) and
contextmenu, commandbar (capture-window.sh; pictures fail for lack of permission, logs as expected) — all pass.
Observation (not changed): `search`'s whole-Mac step logs the status as «Введите хотя бы 2 символа…» while the
results include the project — its `status()` helper picks the first matching label; results are right.
Minor inconsistency left: the column filter's Type value is «Текст» (grouping's title) while the search «Тип ▾» menu
says «Тексты».

**Definition of Done (SPEC.md):**
- [x] Double-click opens zip/7z/tar.gz as folders (scenario archives; rar/tar.bz2/tar.xz share the 7zz/bsdtar paths,
  covered by unit tests of tasks 02/05/07 — no RAR creator here, so no real .rar opened); nested folders, Back/Up,
  Quick Look, open (extract to cache read-only; launching an app was not done in the scenario — it would open on the
  user's screen), copy, drag out (promise) work; writing disabled.
- [x] Encrypted 7z asks and opens with the right one (scenario, header-encrypted); encrypted ZIP by task 05's tests;
  RAR — same 7zz path, not tried with a real file.
- [x] Settings ▸ General switch: double-click extracts with `.extract` (scenarios archives, unzip).
- [x] «Сжать в ▸» ZIP/7z/TAR/TAR.GZ make readable archives; «Распаковать» / «Распаковать в…» (core, panel not
  driven) / «Распаковать всё» extract; ⌘Z removes a created archive.
- [x] ISO opens as its mounted volume in the same tab (scenario iso); CDR/IMG share `DiskImages.isMountable` (unit
  tests); DMG unchanged (existing `diskimage` scenario untouched).
- [x] Details header filters (Type, Size by scenario; Name/dates/Tags by task 06's tests), every view, status bar,
  reset on leaving.
- [x] Search buttons and typed `ext:`/`size:`/Russian keys work without words in an unindexed folder (scenario);
  `kind:`/`date:`/`created:` by task 03's tests (and `тип:` in the scenario).
- [x] check-translations: 0 missing.
- [x] README: Features (archives as folders incl. passwords and the setting, Compress to ▸, Extract to…, disk images,
  column filters, search filters and syntax), Settings (the double-click option), Testing (new scenarios, 7zz with its
  licence note and scripts/build-7zz.sh).
- [x] All tests pass; release build builds cleanly.
Nothing unfinished in this task beyond the noted limits (no screen photos of system-drawn menus, no real RAR/CDR/IMG).
