# 03: Filter model + search syntax + search filtering
**Status:** review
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
- [x] Grouping still produces the same groups (existing tests pass), now via shared bucket code.
- [x] Parser unit tests: every key, Russian aliases, units, ranges, relative dates with a fixed "now", unknowns as words, replace-expression helper.
- [x] Filter model unit tests: OR/AND semantics, every column kind, present-values listing.
- [x] FileSearch builds predicates with filters (unit test on the predicate format) and filters walked items.
- [x] Tests added for the new behaviour; all verification commands pass
## Worker notes
Done; nothing unfinished. Only owned files touched. `swift build` clean (no warnings in these files), `swift test`
168 tests / 40 suites pass (142 + 26 new), `check-translations.py` 1158 texts, 0 missing, 0 unused.

Public API for task 06 (column filters, `Sources/WinEx/FileFilters.swift`):
- `struct FileFilters: Equatable` — values are `FileGrouping.Group` (now `Hashable`; `typealias Value`).
  `static let columns: [FileColumn]` (name, date, created, added, opened, type, size, tags — not `folder`),
  `static func isFilterable(_:)`, `isEmpty`, `activeColumns` (for «Фильтр: …» and the funnel mark),
  `values(in:)`, `isChecked(_:in:)`, `set(_:for:)`, `toggle(_:in:)`, `reset(_ column: FileColumn? = nil)`,
  `matches(_ item:, now:, calendar:)`, `filter(_ items:, now:, calendar:)` (pass one `now` per refilter),
  `menuValues(for:of:)` (present values + checked ones no longer present, in group order),
  `static presentValues(in:of:)`, `static values(of:in:)`.
- Shared buckets in `FileGrouping`: `nameGroup(_:)` (A–H, I–P, Q–Z, 0–9, «Другие»; accents folded),
  `groups(of:by:)` (every tag of an item for "tags"; `group(of:by:)` keeps grouping by the first tag),
  `tagGroup(_:)`, `untaggedGroup`; `group(of:by: "name")` works too. Month names are made once (a filter
  asks for every item); grouping output unchanged (existing tests pass).

Public API for task 09 (search buttons, `Sources/WinEx/SearchSyntax.swift`):
- `SearchSyntax.setting(_ key: Key, to value: String?, in text: String) -> String` — removes every expression of
  that key (any alias, valid or not, a multi-word date phrase whole) and appends `key:value` in the UI language
  (nil value: just removes). Phrases like «на этой неделе» are written unquoted, other values with spaces quoted.
- `SearchSyntax.value(of: Key, in: text) -> String?` — the current valid value as typed (for checkmarks).
- Button values: `SearchSyntax.Key.date/.kind/.size/...`.text, `DatePreset.allCases` (today, yesterday, thisWeek,
  thisMonth, thisYear), `Kind.allCases`, `SizeGroup.allCases` — each `.text` is the token to write (L()'d,
  English in English+Filters.swift; tests check every written text reads back in both languages). Menu titles
  (capitalized labels) are task 09's own texts. Several kinds can be written comma-separated: `тип:видео,музыка`.

Syntax details beyond the spec (cheap, tested): the same key twice = either value (OR), comma lists for kind/ext,
`>=`/`<=`, open ranges (`10MB..`, `..2026-03`), dates as `2026`, `2026-11`, `01.11.2026`, quoted values
(`date:"this week"`), extra aliases (`изменён:`/`modified:` for date, `создано:`, plural kinds, `big`, `картинки`…).
`size:10MB` (bare size) is deliberately not a filter (ambiguous) → a word. Date words: `неделя`/`week` etc.
Weeks start by the calendar's firstWeekday. Sizes are 1024-based like the size groups; size filters leave out
folders (no size) in both Spotlight and the walk.

FileSearch: `SearchRequest.query` (parsed text), `words` now excludes filter expressions, `predicate` = (names
[OR contents of the words]) AND filters, `isTooShort` is false whenever there are filters, the walk calls
`SearchRequest.matches(url, query:)` (words + filters, resource values prefetched). `FileSearch.init`'s
`nameMatch` now takes the item's URL (`@Sendable (URL) -> Bool`) instead of its name — no other caller used it.
Relative dates are resolved when the search starts (a search left open across midnight keeps its «сегодня»).

