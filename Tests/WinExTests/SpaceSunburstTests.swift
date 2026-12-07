import AppKit
import Testing
@testable import WinEx

struct SpaceSunburstTests {
    /// A made-up tree: name → (size, children).
    final class Tree {
        let root = SpaceNode(name: "/r", kind: .folder, parent: nil)
        @discardableResult
        func add(_ name: String, _ size: Int64, kind: SpaceNode.Kind = .folder, in parent: SpaceNode? = nil) -> SpaceNode {
            let node = SpaceNode(name: name, kind: kind, parent: nil)
            node.size = size
            (parent ?? root).adopt(node)
            return node
        }
    }

    func sample() -> SpaceEntry {
        let tree = Tree()
        let a = tree.add("a", 600)
        let a1 = tree.add("a1", 400, in: a)
        let a11 = tree.add("a11", 300, in: a1)
        tree.add("a111", 300, kind: .file, in: a11)
        tree.add("a2", 200, kind: .file, in: a)
        tree.add("b", 300, kind: .file)
        tree.add("c", 100)
        tree.root.size = 1000
        return SpaceTree.snapshot(tree.root, depth: 3)
    }

    @Test func piecesFillTheirParentsSpan() {
        let segments = SpaceSunburstLayout.segments(for: sample())
        let first = segments.filter { $0.level == 1 }
        #expect(first.count == 3)
        #expect(abs(first.map(\.span).reduce(0, +) - 2 * .pi) < 1e-9)
        let a = first[0]
        let inA = segments.filter { $0.level == 2 && $0.start >= a.start - 1e-9 && $0.end <= a.end + 1e-9 }
        #expect(abs(inA.map(\.span).reduce(0, +) - a.span) < 1e-9)
    }

    @Test func atMostThreeRings() {
        let segments = SpaceSunburstLayout.segments(for: sample())
        #expect(segments.map(\.level).max() == 3)
        #expect(!segments.contains { $0.entry?.name == "a111" })
    }

    @Test func branchesKeepTheirColourDeeper() {
        let segments = SpaceSunburstLayout.segments(for: sample())
        let a1 = segments.first { $0.entry?.name == "a1" }
        let c = segments.first { $0.entry?.name == "c" }
        #expect(a1?.branch == 0)
        #expect(c?.branch == 2)
        #expect(segments.first { $0.entry?.name == "b" }?.isFile == true)
    }

    @Test func aVolumeShowsTheSpaceNoFolderAccountsFor() {
        let segments = SpaceSunburstLayout.segments(for: sample(), system: 1000)
        let system = segments.first { $0.role == .system }
        #expect(system.map { abs($0.span - .pi) < 1e-9 } == true)
        let folders = segments.filter { $0.level == 1 && $0.role == .item }.map(\.span).reduce(0, +)
        #expect(abs(folders - .pi) < 1e-9)
    }

    @Test func tinyPiecesAreLeftOut() {
        let tree = Tree()
        tree.add("big", 1_000_000)
        tree.add("tiny", 1)
        tree.root.size = 1_000_001
        let segments = SpaceSunburstLayout.segments(for: SpaceTree.snapshot(tree.root, depth: 3))
        #expect(segments.map { $0.entry?.name } == ["big"])
    }

    @MainActor @Test func drawsWithoutAWindow() {
        let view = SpaceSunburstView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        view.show(sample(), system: 200, free: 500)
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        #expect(rep != nil)
        if let rep { view.cacheDisplay(in: view.bounds, to: rep) }
    }
}

struct SpaceSunburstColourAndLabelTests {
    @Test func aPieceFillingTheCircleGivesItsChildrenTheirOwnColours() {
        let root = SpaceNode(name: "/r", kind: .folder, parent: nil)
        let home = SpaceNode(name: "home", kind: .folder, parent: nil)
        root.adopt(home)
        for (name, size) in [("x", 500), ("y", 300), ("z", 150)] as [(String, Int64)] {
            let node = SpaceNode(name: name, kind: .folder, parent: nil)
            node.size = size
            home.adopt(node)
        }
        home.size = 950
        let small = SpaceNode(name: "small", kind: .folder, parent: nil)
        small.size = 50
        root.adopt(small)
        root.size = 1000
        let segments = SpaceSunburstLayout.segments(for: SpaceTree.snapshot(root, depth: 3))
        let branches = ["home", "x", "y", "z"].map { name in segments.first { $0.entry?.name == name }?.branch }
        #expect(Set(branches.compactMap { $0 }).count == 4)
    }

    @Test func aLabelStaysInsideItsPiece() {
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11)]
        // A half ring on the right, 100…160 from the centre: horizontal text there has ~60 pt
        let long = "00008030-001625262239802E"
        let fitted = SpaceSunburstLayout.fittingLabel(long, attributes: attributes, at: NSPoint(x: 130, y: 0),
                                                       inner: 100, outer: 160, start: 0, end: .pi)
        #expect(fitted.map { $0.0 != long && $0.0.contains("…") && $0.1.width < 60 } == true)
        // Wide enough at the bottom of a full ring: shown whole
        let whole = SpaceSunburstLayout.fittingLabel("Users", attributes: attributes, at: NSPoint(x: 0, y: 130),
                                                      inner: 100, outer: 160, start: 0, end: 2 * .pi)
        #expect(whole?.0 == "Users")
        // A sliver: nothing
        #expect(SpaceSunburstLayout.fittingLabel("Users", attributes: attributes, at: NSPoint(x: 130, y: 0),
                                                 inner: 100, outer: 160, start: .pi / 2 - 0.02, end: .pi / 2 + 0.02) == nil)
    }
}

struct LowSpaceTests {
    let gb: Int64 = 1_000_000_000

    @Test func lowIsUnderTenGigabytesOrATenthOfASmallDisk() {
        #expect(LowSpaceMonitor.threshold(total: 1000 * gb) == 10 * gb)
        #expect(LowSpaceMonitor.threshold(total: 64 * gb) == 6_400_000_000)
        #expect(LowSpaceMonitor.shouldWarn(free: 6 * gb, total: 500 * gb, dismissedAt: nil))
        #expect(!LowSpaceMonitor.shouldWarn(free: 30 * gb, total: 500 * gb, dismissedAt: nil))
    }

    @Test func aDismissedWarningComesBackOnlyWhenTwoMoreGigabytesAreGone() {
        #expect(!LowSpaceMonitor.shouldWarn(free: 5 * gb, total: 500 * gb, dismissedAt: 6 * gb))
        #expect(LowSpaceMonitor.shouldWarn(free: 4 * gb, total: 500 * gb, dismissedAt: 6 * gb))
    }
}

struct SpaceBubbleTests {
    @Test func bubblesDoNotOverlap() {
        let radii: [CGFloat] = [50, 40, 33, 30, 21, 20, 14, 10, 9, 8, 6, 5, 5, 4, 3]
        let centers = SpaceBubbleLayout.pack(radii, gap: 1)
        #expect(centers.count == radii.count)
        for i in radii.indices {
            for j in radii.indices where j > i {
                let d = hypot(centers[i].x - centers[j].x, centers[i].y - centers[j].y)
                #expect(d >= radii[i] + radii[j] + 1 - 0.05)
            }
        }
    }

    @Test func smallItemsShareOneBubbleAndColoursMatchTheList() {
        let root = SpaceNode(name: "/r", kind: .folder, parent: nil)
        for (name, size) in [("big", 1_000_000), ("mid", 300_000), ("crumb", 10)] as [(String, Int64)] {
            let node = SpaceNode(name: name, kind: .folder, parent: nil)
            node.size = size
            root.adopt(node)
        }
        root.size = 1_300_010
        let bubbles = SpaceBubbleLayout.bubbles(for: SpaceTree.snapshot(root, depth: 1), system: 500_000)
        #expect(bubbles.map { $0.entry?.name ?? "system" } == ["big", "system", "mid", "Прочее"] ||
                bubbles.map { $0.entry?.name ?? "system" } == ["big", "system", "mid"])
        #expect(bubbles.first { $0.entry?.name == "mid" }?.branch == 1)
        let placed = SpaceBubbleLayout.layout(bubbles, in: NSRect(x: 0, y: 0, width: 600, height: 400))
        for bubble in placed {
            #expect(bubble.center.x - bubble.radius >= 15 && bubble.center.x + bubble.radius <= 585)
            #expect(bubble.center.y - bubble.radius >= 15 && bubble.center.y + bubble.radius <= 385)
        }
    }
}

struct SpaceBubbleSettleTests {
    func bubbles(_ sizes: [(String, Int64)]) -> [SpaceBubble] {
        let root = SpaceNode(name: "/r", kind: .folder, parent: nil)
        for (name, size) in sizes {
            let node = SpaceNode(name: name, kind: .folder, parent: nil)
            node.size = size
            root.adopt(node)
        }
        root.size = sizes.map(\.1).reduce(0, +)
        return SpaceBubbleLayout.bubbles(for: SpaceTree.snapshot(root, depth: 1), system: 0)
    }

    @Test func aSmallChangeKeepsTheBubblesInPlace() {
        let bounds = NSRect(x: 0, y: 0, width: 600, height: 400)
        let placed = SpaceBubbleLayout.layout(bubbles([("a", 1000), ("b", 600), ("c", 590), ("d", 100)]), in: bounds)
        // b and c swap places by size: still where they were
        let next = bubbles([("a", 990), ("b", 588), ("c", 595), ("d", 101)])
        let settled = SpaceBubbleLayout.settle(placed, to: next, in: bounds)
        #expect(settled != nil)
        for bubble in settled ?? [] {
            let before = placed.first { $0.key == bubble.key }
            #expect(before.map { $0.center == bubble.center } == true)
        }
    }

    @Test func aNewItemOrABigChangeArrangesAfresh() {
        let bounds = NSRect(x: 0, y: 0, width: 600, height: 400)
        let placed = SpaceBubbleLayout.layout(bubbles([("a", 1000), ("b", 600)]), in: bounds)
        #expect(SpaceBubbleLayout.settle(placed, to: bubbles([("a", 1000), ("b", 600), ("c", 300)]), in: bounds) == nil)
        #expect(SpaceBubbleLayout.settle(placed, to: bubbles([("a", 1000), ("b", 200)]), in: bounds) == nil)
    }
}
