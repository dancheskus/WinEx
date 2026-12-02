# 03: Filter model + search syntax + search filtering
**Status:** todo
**Blocked by:** 01
**Owns files:** Sources/WinEx/FileFilters.swift (new), Sources/WinEx/SearchSyntax.swift (new), Sources/WinEx/FileSearch.swift, Sources/WinEx/FileGrouping.swift, Tests/WinExTests/FileFiltersTests.swift (new), Tests/WinExTests/SearchSyntaxTests.swift (new), Sources/WinEx/Localization/English+Filters.swift
## What to build
Logic only (spec decisions 12, 15, 16):
- Column filter model: per column a set of checked values; OR within a column, AND across. Value buckets: Name
  (A–H, I–P, Q–Z, 0–9, other), Type (kind titles as grouping uses), Size and date buckets shared with `FileGrouping`
  (extract the bucket functions so grouping and filters use the same code), Tags (each tag + «Без тегов»).
  `matches(item)` + "which values are present in these items".
- Search syntax parser: text → words + filters. Keys `kind:`/`тип:`, `ext:`/`расширение:`, `size:`/`размер:`,
  `date:`/`дата:` (modified), `created:`/`создан:`. Values per spec 15 (kinds in RU/EN, ext with or without dot, size
  group names / `>10MB` / `<1ГБ` / `10MB..1GB`, date words / ISO dates / ranges / `>date`). Unknown key or value → plain
  word. A function to set/replace one key's expression in a text (for task 09's buttons).
- `FileSearch`: Spotlight predicate gets the filters (kMDItemContentTypeTree, kMDItemFSSize, kMDItemFSContentChangeDate,
  kMDItemFSCreationDate, extension); the by-name walk of unindexed folders applies the same filters; a request with
  filters and no words is valid (not "too short").
## Acceptance criteria
- [ ] Grouping still produces the same groups (existing tests pass), now via shared bucket code.
- [ ] Parser unit tests: every key, Russian aliases, units, ranges, relative dates with a fixed "now", unknowns as words, replace-expression helper.
- [ ] Filter model unit tests: OR/AND semantics, every column kind, present-values listing.
- [ ] FileSearch builds predicates with filters (unit test on the predicate format) and filters walked items.
- [ ] Tests added for the new behaviour; all verification commands pass
## Worker notes
