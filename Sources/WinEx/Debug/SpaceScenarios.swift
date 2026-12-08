#if DEBUG
import AppKit

// «Анализ места»: `space` (a made-up folder: scan, rings, going in, marks, Trash, ⌘Z, the disk
// changing) and `spaceperf` (the whole startup disk scanned, read only: how long, how many files).
extension Scenarios {
    static func space(_ s: Scenario) {
        let fm = FileManager.default
        let root = s.sandbox.appendingPathComponent("Space", isDirectory: true)
        func write(_ path: String, _ megabytes: Double) {
            let url = root.appendingPathComponent(path)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            fm.createFile(atPath: url.path, contents: Data(repeating: 0x5A, count: Int(megabytes * 1_000_000)))
        }
        write("Videos/holiday.mov", 18)
        write("Videos/Old/clip1.mp4", 6)
        write("Videos/Old/clip2.mp4", 4)
        write("Photos/2025/a.heic", 3)
        write("Photos/2025/b.heic", 2.5)
        write("Photos/2026/c.heic", 2)
        write("Projects/App/build/output.bin", 9)
        write("Projects/App/Sources/main.swift", 0.05)
        write("Projects/Site/node_modules/pkg/index.js", 3.5)
        write("Tool.app/Contents/MacOS/Tool", 5)
        write("archive.zip", 7)
        for i in 0..<16 { write("Notes/note\(i).txt", 0.004) }
        let root2 = root.resolvingSymlinksInPath()
        func window() -> SpaceAnalysisWindowController? { SpaceAnalysisWindowController.debugLast }
        func report() {
            s.note("  at \(window()?.debugCurrent.lastPathComponent ?? "-"): \(window()?.debugRows ?? [])")
            s.note("  status: \(window()?.debugStatus ?? "-")")
        }
        let flow = ScenarioFlow(s)
        flow.step("open the analysis") { SpaceAnalysisWindowController.show(for: root2) }
        flow.wait("scanned", until: { window()?.debugScan.progress.state == .done }) { _ in
            report()
            s.note("  expect Videos 28 MB first, Projects, Photos, archive.zip, Tool.app; small notes in Прочее")
            picture(s, window()?.window?.contentView, "0-root")
            picture(s, window()?.debugBubbles, "0-bubbles")
        }
        flow.step("go into Videos", after: 0.5) { window()?.debugEnter(root2.appendingPathComponent("Videos")) }
        flow.step("", after: 0.6) {
            report()
            s.note("  expect holiday.mov, Old")
            picture(s, window()?.window?.contentView, "1-videos")
        }
        flow.step("mark holiday.mov and Old/clip1.mp4, then Old") {
            window()?.debugMark(root2.appendingPathComponent("Videos/holiday.mov"))
            window()?.debugMark(root2.appendingPathComponent("Videos/Old/clip1.mp4"))
            window()?.debugMark(root2.appendingPathComponent("Videos/Old"))
            report()
            s.note("  expect Выбрано: 2 · 28 MB (clip1 goes with Old)")
        }
        flow.step("bubbles: hover, then tick Old off and on with its checkbox") {
            window()?.debugBubbles.debugPoint(at: "Old", onCheck: true, click: true)
            s.note("  after one click: \(window()?.debugStatus ?? "")  expect Выбрано: 2 · 24 MB (clip1 marked on its own comes back)")
            window()?.debugBubbles.debugPoint(at: "Old", onCheck: false, click: false)
            picture(s, window()?.debugBubbles, "1-marked-bubbles")
            window()?.debugBubbles.debugPoint(at: "Old", onCheck: true, click: true)
            s.note("  after two: \(window()?.debugStatus ?? "")  expect Выбрано: 2 · 28 MB")
        }
        flow.step("review") { window()?.debugReview() }
        flow.step("", after: 0.6) {
            s.note("  review: \(SpaceRemoval.debugLast?.debugItems.map { $0.url.lastPathComponent } ?? [])  expect holiday.mov, Old")
            picture(s, window()?.window?.attachedSheet?.contentView, "2-review")
            SpaceRemoval.debugLast?.debugConfirm()
        }
        flow.wait("moved to the Trash", until: { !fm.fileExists(atPath: root2.appendingPathComponent("Videos/holiday.mov").path) }) { _ in }
        flow.step("", after: 1.0) {
            report()
            s.note("  expect Videos empty, total smaller; sheet: \(window()?.window?.attachedSheet != nil)")
            if let sheet = window()?.window?.attachedSheet?.contentView {
                s.note("  result: \(s.findAll(NSTextField.self, in: sheet).map(\.stringValue).filter { !$0.isEmpty })")
                s.note("  buttons: \(s.findAll(NSButton.self, in: sheet).map(\.title))")
                picture(s, sheet, "3-result")
            }
            if let sheet = window()?.window?.attachedSheet { window()?.window?.endSheet(sheet) }
        }
        flow.step("⌘Z") {
            window()?.window?.makeKeyAndOrderFront(nil)
            s.key("z", code: 6, modifiers: .command, viaMenu: true)
            FileUndo.waitForFileWork()
            s.note("  back on disk: \(fm.fileExists(atPath: root2.appendingPathComponent("Videos/holiday.mov").path))")
        }
        flow.wait("the analysis sees them back", timeout: 12, until: {
            window()?.debugRows.contains { $0.hasPrefix("holiday.mov") } == true
        }) { met in report(); s.note("  followed the disk: \(met)") }
        flow.step("a file appears outside") { write("Videos/new-download.dmg", 12) }
        flow.wait("the analysis sees it", timeout: 12, until: {
            window()?.debugRows.contains { $0.hasPrefix("new-download.dmg") } == true
        }) { met in report(); s.note("  followed the disk: \(met)") }
        flow.step("close, open again: from memory") {
            window()?.window?.close()
            SpaceAnalysisWindowController.show(for: root2)
            report()
            s.note("  expect «Сканировано …» at once")
            picture(s, window()?.window?.contentView, "4-reopened")
        }
        flow.step("a folder inside: from the same scan") {
            SpaceAnalysisWindowController.show(for: root2.appendingPathComponent("Photos"))
            s.note("  same scan: \(window()?.debugScan === SpaceScans.existing(for: root2))")
            report()
            window()?.window?.close()
        }
        flow.cleanup = {
            for scan in SpaceScans.all { SpaceScans.discard(scan) }
        }
        flow.start()
    }

    /// «Мало места на диске»: made-up figures for the startup disk, the card in the screen's corner, ×, and back.
    static func lowSpace(_ s: Scenario) {
        let gb: Int64 = 1_000_000_000
        func toast() -> String { LowSpacePopup.shared.debugText }
        let flow = ScenarioFlow(s)
        flow.step("6.1 GB free of 500") {
            LowSpaceMonitor.debugFigures = (500 * gb, 6_100_000_000)
            LowSpacePopup.shared.start()
            LowSpaceMonitor.shared.check()
        }
        flow.step("", after: 0.6) {
            s.note("  card: \(toast())  expect «Мало места на диске: свободно 6,1 ГБ»")
            if let frame = LowSpacePopup.shared.debugPanel?.frame, let screen = NSScreen.main?.visibleFrame {
                s.note("  corner: right gap \(Int(screen.maxX - frame.maxX)), bottom gap \(Int(frame.minY - screen.minY))  expect 16, 16")
            }
            picture(s, LowSpacePopup.shared.debugPanel?.contentView, "0-low")
            // A click on the card away from its buttons: nothing happens (only the buttons act)
            if let panel = LowSpacePopup.shared.debugPanel, let card = panel.contentView {
                let point = NSPoint(x: card.bounds.maxX - 8, y: card.bounds.maxY - 8)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        panel.sendEvent(event)
                    }
                }
                let analysis = SpaceAnalysisWindowController.debugLast?.window?.isVisible == true
                s.note("  after a click on its empty corner: «\(toast())», analysis open \(analysis)  expect the card still there, false")
            }
            LowSpaceMonitor.shared.dismiss()
            s.note("  after ×: «\(toast())»  expect empty")
        }
        flow.step("5 GB free: still dismissed") {
            LowSpaceMonitor.debugFigures = (500 * gb, 5 * gb)
            LowSpaceMonitor.shared.check()
        }
        flow.step("", after: 0.4) {
            s.note("  card: «\(toast())»  expect empty")
            LowSpaceMonitor.debugFigures = (500 * gb, 3_900_000_000)
            LowSpaceMonitor.shared.check()
        }
        flow.step("", after: 0.4) { s.note("  3.9 GB: \(toast())  expect back") }
        flow.step("40 GB free") {
            LowSpaceMonitor.debugFigures = (500 * gb, 40 * gb)
            LowSpaceMonitor.shared.check()
        }
        flow.step("", after: 0.4) { s.note("  card: «\(toast())»  expect empty") }
        flow.cleanup = { LowSpaceMonitor.debugFigures = nil }
        flow.start()
    }

    static func spacePerf(_ s: Scenario) {
        func window() -> SpaceAnalysisWindowController? { SpaceAnalysisWindowController.debugLast }
        let started = Date()
        let flow = ScenarioFlow(s)
        flow.step("analyse /") { SpaceAnalysisWindowController.show(for: URL(fileURLWithPath: "/")) }
        flow.wait("scanned", timeout: 600, until: { window()?.debugScan.progress.state != .scanning }) { _ in
            let p = window()?.debugScan.progress
            s.note(String(format: "  %.1f s, %d files, %@, denied %d", Date().timeIntervalSince(started), p?.files ?? 0,
                          SpaceSunburstView.bytes(p?.bytes ?? 0), p?.denied ?? 0))
            s.note("  rows: \(window()?.debugRows ?? [])")
            s.note("  status: \(window()?.debugStatus ?? "")")
        }
        flow.step("", after: 1.0) {
            s.note("  bubbles: \(window()?.debugBubbles.debugBubbles.map { $0.entry?.name ?? "Система" } ?? [])")
            picture(s, window()?.window?.contentView, "root")
            window()?.debugShowRings(true)
        }
        flow.step("", after: 1.0) {
            picture(s, window()?.window?.contentView, "root-rings")
            window()?.debugShowRings(false)
        }
        flow.step("into Users") { window()?.debugEnter(URL(fileURLWithPath: "/Users")) }
        flow.step("", after: 0.6) {
            s.note("  rows: \(window()?.debugRows ?? [])")
            picture(s, window()?.window?.contentView, "users")
        }
        flow.cleanup = { for scan in SpaceScans.all { SpaceScans.discard(scan) } }
        flow.start()
    }
}
#endif
