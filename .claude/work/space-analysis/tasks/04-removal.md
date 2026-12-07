# 04: Removal: review → Trash → result
**Status:** done
**Blocked by:** 01
**Owns files:** Sources/WinEx/SpaceRemoval.swift, Tests/WinExTests/SpaceRemovalTests.swift
## What to build
Sheet/window flow attached to a parent window (decision 5): review list (icon, name, path, size, checkbox, «Выбрано N · X»), «Переместить в Корзину» via FileOperations.start(.trash…) so one ⌘Z restores all; progress with «Остановить»; result «N элементов · X перенесено в Корзину», failures listed with reasons, button «Удалить их из Корзины навсегда (X)» with confirmation that deletes only the moved items (their new Trash URLs). Calls back with trashed original URLs so the tree drops them.
## Acceptance criteria
- [x] Only marked items (ancestor absorbs descendants) are moved; one undo step
- [x] Failures shown; permanent delete touches only moved items, after confirmation
- [x] Completion callback with removed URLs
- [x] Tests for the selection/size logic; swift build/test pass
## Worker notes
