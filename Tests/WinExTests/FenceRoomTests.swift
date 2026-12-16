import AppKit
import Testing
@testable import WinEx

/// Fences shown on a monitor too small for them (an arrangement from a bigger monitor): never on
/// top of each other.
@Suite struct FenceRoomTests {
    // A laptop's icon area, spots every 24 pt, sizes from 120 × 140 up in steps of 100
    let area = NSRect(x: 0, y: 30, width: 1710, height: 1020)
    var spots: FenceRoom.Spots {
        FenceRoom.Spots(xs: Array(stride(from: 8, through: 1702, by: 24)), ys: Array(stride(from: 38, through: 1042, by: 24)),
                        widths: Array(stride(from: 120, through: 1694, by: 100)), heights: Array(stride(from: 140, through: 1004, by: 100)),
                        bounds: area.insetBy(dx: 8, dy: 8))
    }

    func place(_ frames: [NSRect], blocked: [NSRect] = []) -> [NSRect] {
        FenceRoom.place(frames.map { FenceRoom.Item(frame: $0) }, blocked: blocked, spots: spots, spacing: 8)
    }

    func noneOverlap(_ frames: [NSRect]) -> Bool {
        for (i, a) in frames.enumerated() {
            for b in frames[(i + 1)...] where a.intersects(b) { return false }
        }
        return true
    }

    @Test func fencesWithRoomStayWhereTheyAre() {
        let frames = [NSRect(x: 100, y: 100, width: 400, height: 300), NSRect(x: 600, y: 100, width: 400, height: 300)]
        #expect(place(frames) == frames)
    }

    @Test func aFenceOnTopOfAnotherMovesBesideIt() {
        let frames = [NSRect(x: 100, y: 100, width: 400, height: 300), NSRect(x: 300, y: 200, width: 400, height: 300)]
        let result = place(frames)
        #expect(result[0] == frames[0])
        #expect(result[1].size == frames[1].size)
        #expect(noneOverlap(result))
    }

    @Test func theUsersSevenZonesOnTheLaptopDontOverlap() {
        // Set up on a 2560 × 1440 monitor, shown on the laptop after clamping: piled up
        let frames = [NSRect(x: 490, y: 46, width: 592, height: 279), NSRect(x: 1100, y: 46, width: 592, height: 279),
                      NSRect(x: 1100, y: 343, width: 344, height: 169), NSRect(x: 1460, y: 342, width: 232, height: 170),
                      NSRect(x: 1100, y: 529, width: 592, height: 169), NSRect(x: 490, y: 343, width: 592, height: 309),
                      NSRect(x: 490, y: 668, width: 593, height: 170)]
        let widgets = [NSRect(x: 16, y: 50, width: 344, height: 160), NSRect(x: 16, y: 410, width: 344, height: 345)]
        let result = place(frames, blocked: widgets)
        #expect(noneOverlap(result))
        for frame in result { #expect(!widgets.contains { $0.intersects(frame) }) }
    }

    @Test func withNoRoomAtItsSizeAFenceIsShownSmaller() {
        // The whole area taken but a strip at the bottom
        let big = NSRect(x: 8, y: 38, width: 1694, height: 700)
        let result = place([big, NSRect(x: 100, y: 100, width: 600, height: 400)])
        #expect(result[0] == big)
        #expect(result[1].width <= 600 && result[1].height < 400)
        #expect(!result[1].intersects(big))
        #expect(area.contains(result[1]))
    }

    @Test func aFenceAtItsPlaceMayStayOverAWidgetButAMovedOneAvoidsIt() {
        let widget = NSRect(x: 100, y: 100, width: 300, height: 300)
        let own = NSRect(x: 50, y: 50, width: 200, height: 200)
        let kept = FenceRoom.place([FenceRoom.Item(frame: own, avoidsBlocked: false)], blocked: [widget], spots: spots, spacing: 8)
        #expect(kept == [own])
        let moved = FenceRoom.place([FenceRoom.Item(frame: own)], blocked: [widget], spots: spots, spacing: 8)
        #expect(!moved[0].intersects(widget))
    }
}
