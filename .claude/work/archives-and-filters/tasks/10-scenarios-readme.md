# 10: Scenarios, README, final check
**Status:** todo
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
- [ ] New scenarios pass; existing scenarios `unzip`, `search`, `fileops`, `contextmenu`, `commandbar` pass.
- [ ] README updated; `check-translations.py` 0 missing / 0 unused, no duplicates.
- [ ] Every Definition of Done item in SPEC.md is ticked or explicitly reported.
- [ ] Tests added for the new behaviour; all verification commands pass
## Worker notes
