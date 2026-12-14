#if DEBUG
import AppKit

// «Пора очистить Корзину»: `trashreminder` — made-up Trash sizes after something is put in the
// Trash: the card in the corner, «Игнорировать» and back, «Очистить Корзину», off in Settings.
extension Scenarios {
    static func trashReminder(_ s: Scenario) {
        let gb: Int64 = 1_000_000_000
        func card() -> String { TrashReminderPopup.shared.debugText.replacingOccurrences(of: "\n", with: " / ") }
        func trashed(_ size: Int64) {
            TrashReminder.debugSize = size
            TrashReminder.shared.trashChanged()
        }
        var emptied = 0
        TrashReminder.debugEmpty = { emptied += 1 }
        Settings.trashReminder = true
        Settings.trashReminderLimit = 2 * gb
        AppDefaults.store.removeObject(forKey: "trashReminderIgnoredAt")
        let flow = ScenarioFlow(s)
        flow.step("1.5 GB in the Trash") { trashed(1_500_000_000) }
        flow.step("", after: 0.4) {
            s.note("  card: «\(card())»  expect empty")
            trashed(2_480_000_000)
        }
        flow.step("2.48 GB", after: 0.6) {
            s.note("  card: «\(card())»  expect «Пора очистить Корзину / Файлы в Корзине занимают 2,48 ГБ.»")
            if let frame = TrashReminderPopup.shared.debugPanel?.frame, let screen = NSScreen.main?.visibleFrame {
                s.note("  corner: right gap \(Int(screen.maxX - frame.maxX)), bottom gap \(Int(frame.minY - screen.minY))  expect 16, 16")
            }
            picture(s, TrashReminderPopup.shared.debugPanel?.contentView, "0-trash")
            // ⌘Z: the file comes back out of the Trash, it's 1.5 GB again
            trashed(1_500_000_000)
        }
        flow.step("⌘Z: 1.5 GB again", after: 0.6) {
            s.note("  card: «\(card())»  expect empty (gone with the undo)")
            trashed(2_480_000_000)
        }
        flow.step("deleted again: 2.48 GB", after: 0.6) {
            s.note("  card: «\(card())»  expect back")
            TrashReminderPopup.shared.debugPress(L("Игнорировать"))
            s.note("  after «Игнорировать»: «\(card())»  expect empty")
            trashed(3_500_000_000)
        }
        flow.step("3.5 GB: still ignored", after: 0.4) {
            s.note("  card: «\(card())»  expect empty")
            trashed(4_600_000_000)
        }
        flow.step("4.6 GB: another 2 GB on", after: 0.4) {
            s.note("  card: «\(card())»  expect back, 4,6 ГБ")
            TrashReminderPopup.shared.debugPress(L("Очистить Корзину"))
            s.note("  after «Очистить Корзину»: emptied \(emptied), card «\(card())»  expect 1, empty")
            trashed(0)
        }
        flow.step("emptied", after: 0.4) {
            s.note("  card: «\(card())»  expect empty")
            trashed(2_100_000_000)
        }
        flow.step("2.1 GB after emptying", after: 0.4) {
            s.note("  card: «\(card())»  expect back (emptying starts over)")
            Settings.trashReminder = false
            TrashReminder.shared.withdraw()
            trashed(9 * gb)
        }
        flow.step("off in Settings: 9 GB", after: 0.4) {
            s.note("  card: «\(card())»  expect empty")
            Settings.trashReminder = true
            Settings.trashReminderLimit = 10 * gb
            trashed(9 * gb)
        }
        flow.step("limit 10 GB: 9 GB", after: 0.4) {
            s.note("  card: «\(card())»  expect empty")
            LowSpaceMonitor.debugFigures = (500 * gb, 3 * gb)
            LowSpacePopup.shared.start()
            LowSpaceMonitor.shared.check()
        }
        flow.step("with the low-space card up", after: 0.6) {
            Settings.trashReminderLimit = 2 * gb
            trashed(12 * gb)
        }
        flow.step("", after: 0.6) {
            let low = LowSpacePopup.shared.debugPanel?.frame ?? .zero
            let trash = TrashReminderPopup.shared.debugPanel?.frame ?? .zero
            s.note("  card: «\(card())»  stacked above low space: \(trash.minY >= low.maxY)  expect 12 ГБ, true")
        }
        flow.cleanup = {
            TrashReminder.debugSize = nil
            TrashReminder.debugEmpty = nil
            LowSpaceMonitor.debugFigures = nil
        }
        flow.start()
    }
}
#endif
