# 02: Sunburst rings view
**Status:** done
**Blocked by:** 01
**Owns files:** Sources/WinEx/SpaceSunburstView.swift, Tests/WinExTests/SpaceSunburstTests.swift
## What to build
NSView drawing the current node in the centre (name, size) and 3 rings (decision 2) with colour by branch (decision 3), native look (decision 4). Small sectors (<1%) merged into «Прочее». Labels where they fit. Hover highlights a sector and reports it (for tooltip/list sync); click on a folder sector → onOpen, on centre → onUp; right-click → onMenu. Animated transition between levels. Optional extra sectors for a volume root: grey «Система и недоступное» and free space (decision 8). Pure layout function (node → [segment(level, startAngle, endAngle, node)]) unit-tested.
## Acceptance criteria
- [x] Layout: angles of children sum to parent's span; at most 3 rings; tiny sectors merged
- [x] Colours by branch, lighter with depth; files muted
- [x] Hover/click/centre/right-click callbacks; animation between levels
- [x] Volume extra sectors rendered
- [x] Tests added; swift build/test pass
## Worker notes
