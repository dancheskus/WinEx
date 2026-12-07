import AppKit
import QuartzCore

/// One bubble: an item of the folder shown (or «Прочее», or a volume's «Система»), its area by size.
struct SpaceBubble {
    let entry: SpaceEntry?
    let role: SpaceSegment.Role
    /// Colour index, the same as the list row's (the item's place among the folder's items).
    let branch: Int
    let size: Int64
    var center = NSPoint.zero
    var radius: CGFloat = 0

    var isFile: Bool { entry?.kind == .file }
    /// The same bubble from one picture of the folder to the next.
    var key: String {
        switch role {
        case .item: "item:" + (entry?.name ?? "")
        case .other: "other"
        case .system: "system"
        case .free: "free"
        }
    }
}

enum SpaceBubbleLayout {
    /// At most this many items get a bubble of their own; the rest share «Прочее».
    static let maxBubbles = 24
    /// Smaller than this share of the biggest item, an item goes to «Прочее» (a bubble too small to read).
    static let minimumShare = 1.0 / 250

    /// The bubbles for `entry`'s items, plus «Система» at a volume's root; not yet placed.
    static func bubbles(for entry: SpaceEntry, system: Int64 = 0) -> [SpaceBubble] {
        let items = entry.children.enumerated().filter { !$0.element.isOther && $0.element.size > 0 }
        let biggest = Double(max(items.map(\.element.size).max() ?? 0, system, 1))
        var result: [SpaceBubble] = []
        var restSize: Int64 = 0, restCount = 0, restItems = 0
        for (i, child) in items {
            if result.count < maxBubbles, Double(child.size) / biggest >= minimumShare {
                result.append(SpaceBubble(entry: child, role: .item, branch: i, size: child.size))
            } else {
                restSize += child.size
                restCount += 1
                restItems += child.items + 1
            }
        }
        // What the snapshot already gathered into its own «Прочее» joins the rest
        if let other = entry.children.first(where: \.isOther) {
            restSize += other.size
            restCount += other.otherCount
            restItems += other.items
        }
        if restSize > 0, Double(restSize) / biggest >= minimumShare / 2 {
            result.append(SpaceBubble(entry: .other(of: entry.node, size: restSize, count: restCount, items: restItems),
                                      role: .other, branch: -1, size: restSize))
        }
        if system > 0, Double(system) / biggest >= minimumShare {
            result.append(SpaceBubble(entry: nil, role: .system, branch: -1, size: system))
        }
        return result.sorted { $0.size > $1.size }
    }

    /// Circles of these radii, biggest first, packed tightly around the origin without
    /// overlapping: each next one touches two placed ones (or one) as near the middle as it can.
    static func pack(_ radii: [CGFloat], gap: CGFloat = 0) -> [NSPoint] {
        var centers: [NSPoint] = []
        var placed: [CGFloat] = []
        func free(_ point: NSPoint, _ radius: CGFloat) -> Bool {
            for (c, r) in zip(centers, placed) where hypot(point.x - c.x, point.y - c.y) < r + radius + gap - 0.01 { return false }
            return true
        }
        for radius in radii {
            if centers.isEmpty {
                centers.append(.zero)
                placed.append(radius)
                continue
            }
            var candidates: [NSPoint] = []
            // Touching one circle, all round it
            for (c, r) in zip(centers, placed) {
                let d = r + radius + gap
                for k in 0..<24 {
                    let a = Double(k) / 24 * 2 * .pi
                    candidates.append(NSPoint(x: c.x + d * CGFloat(cos(a)), y: c.y + d * CGFloat(sin(a))))
                }
            }
            // Touching two circles at once
            for i in centers.indices {
                for j in centers.indices where j > i {
                    let a = centers[i], b = centers[j]
                    let ra = placed[i] + radius + gap, rb = placed[j] + radius + gap
                    let dx = b.x - a.x, dy = b.y - a.y
                    let d = hypot(dx, dy)
                    guard d > 0, d <= ra + rb, d >= abs(ra - rb) else { continue }
                    let along = (ra * ra - rb * rb + d * d) / (2 * d)
                    let h = sqrt(max(0, ra * ra - along * along))
                    let mx = a.x + along * dx / d, my = a.y + along * dy / d
                    candidates.append(NSPoint(x: mx + h * dy / d, y: my - h * dx / d))
                    candidates.append(NSPoint(x: mx - h * dy / d, y: my + h * dx / d))
                }
            }
            // Nearest the middle (a little wider than tall, as the view usually is)
            let best = candidates.filter { free($0, radius) }
                .min { hypot($0.x * 0.8, $0.y) + radius < hypot($1.x * 0.8, $1.y) + radius } ?? NSPoint(x: 0, y: (placed.first ?? 0) * 3)
            centers.append(best)
            placed.append(radius)
        }
        return centers
    }

    /// The bubbles placed and scaled to fill `bounds` (a little inset).
    static func layout(_ bubbles: [SpaceBubble], in bounds: NSRect) -> [SpaceBubble] {
        guard !bubbles.isEmpty, bounds.width > 20, bounds.height > 20 else { return [] }
        let radii = bubbles.map { CGFloat(sqrt(Double($0.size))) }
        let scaleGuess = (radii.first ?? 1) / 40
        let centers = pack(radii, gap: scaleGuess * 3)
        var minX = CGFloat.infinity, maxX = -CGFloat.infinity, minY = CGFloat.infinity, maxY = -CGFloat.infinity
        for (c, r) in zip(centers, radii) {
            minX = min(minX, c.x - r); maxX = max(maxX, c.x + r)
            minY = min(minY, c.y - r); maxY = max(maxY, c.y + r)
        }
        // Room round the edge for a glow and the checkbox badges
        let area = bounds.insetBy(dx: 22, dy: 22)
        let scale = min(area.width / max(maxX - minX, 1), area.height / max(maxY - minY, 1))
        let offset = NSPoint(x: area.midX - (minX + maxX) / 2 * scale, y: area.midY - (minY + maxY) / 2 * scale)
        return zip(bubbles, zip(centers, radii)).map { bubble, placed in
            var bubble = bubble
            bubble.center = NSPoint(x: offset.x + placed.0.x * scale, y: offset.y + placed.0.y * scale)
            bubble.radius = placed.1 * scale
            return bubble
        }
    }

    /// The new figures in the old places: when the same bubbles are shown again with sizes that
    /// moved a little (the disk changing, «Система» with it), each keeps its centre and only its
    /// radius follows its size — nil when the set changed or a grown one would touch another or
    /// the edge (then everything is placed afresh).
    static func settle(_ placed: [SpaceBubble], to next: [SpaceBubble], in bounds: NSRect) -> [SpaceBubble]? {
        guard !placed.isEmpty, placed.count == next.count else { return nil }
        let old = Dictionary(placed.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        guard old.count == placed.count else { return nil }
        var result: [SpaceBubble] = []
        for bubble in next {
            // A big change (a folder emptied, a large download) is worth a new arrangement
            guard let before = old[bubble.key], before.size > 0,
                  abs(Double(bubble.size) / Double(before.size) - 1) < 0.15 else { return nil }
            var moved = bubble
            moved.center = before.center
            moved.radius = before.radius * CGFloat(sqrt(Double(bubble.size) / Double(before.size)))
            result.append(moved)
        }
        let area = bounds.insetBy(dx: 6, dy: 6)
        for (i, a) in result.enumerated() {
            guard area.contains(NSRect(x: a.center.x - a.radius, y: a.center.y - a.radius, width: a.radius * 2, height: a.radius * 2)) else { return nil }
            for b in result[(i + 1)...] where hypot(a.center.x - b.center.x, a.center.y - b.center.y) < a.radius + b.radius - 0.5 { return nil }
        }
        return result
    }

    static func color(for bubble: SpaceBubble) -> NSColor {
        switch bubble.role {
        case .system: return NSColor.systemGray.withAlphaComponent(0.45)
        case .other, .free: return NSColor.systemGray.withAlphaComponent(0.55)
        case .item: break
        }
        let palette = SpaceSunburstLayout.palette
        var color = palette[((bubble.branch % palette.count) + palette.count) % palette.count]
        if bubble.isFile { color = color.blended(withFraction: 0.45, of: .systemGray) ?? color }
        return color
    }
}

/// Bubbles: what's in the folder, each item a circle whose area is its size, the biggest in the
/// middle. Hover shows a tip; a click on a folder goes in, on the empty space around goes up;
/// a right click asks for the item's menu. The same callbacks as the rings.
final class SpaceBubbleView: NSView {
    var onOpen: ((SpaceEntry) -> Void)?
    var onUp: (() -> Void)?
    var onSelect: ((SpaceEntry) -> Void)?
    var onHover: ((SpaceEntry?) -> Void)?
    var onMenu: ((SpaceEntry) -> NSMenu?)?
    var canGoUp = false
    /// Whether an item is marked for removal, and whether its mark can change (not when a folder
    /// above it is marked: it goes with that one). nil: it can't be marked.
    var markState: ((SpaceEntry) -> (checked: Bool, enabled: Bool)?)?
    var onMark: ((SpaceEntry, Bool) -> Void)?
    /// The item's icon (a folder's, a file's), drawn in its bubble.
    var iconFor: ((SpaceEntry) -> NSImage?)?
    var highlighted: ObjectIdentifier? { didSet { if oldValue != highlighted { needsDisplay = true } } }

    private var entry: SpaceEntry?
    private var system: Int64 = 0
    private var unplaced: [SpaceBubble] = []
    private var bubbles: [SpaceBubble] = []
    private var laidOutFor: NSSize = .zero
    private var hovered: Int? { didSet { if oldValue != hovered { needsDisplay = true } } }
    private var mouse: NSPoint?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Shows `entry`'s items. `transition`: entering or leaving a folder (not 0) fades the new picture in.
    func show(_ entry: SpaceEntry, system: Int64 = 0, transition: Int = 0) {
        let hoveredKey = hovered.flatMap { bubbles.indices.contains($0) ? bubbles[$0].key : nil }
        let sameFolder = self.entry?.url.path == entry.url.path
        self.entry = entry
        self.system = system
        unplaced = SpaceBubbleLayout.bubbles(for: entry, system: system)
        // The same folder again (its sizes moved): the bubbles stay where they are if they can
        if transition == 0, sameFolder, laidOutFor == bounds.size,
           let settled = SpaceBubbleLayout.settle(bubbles, to: unplaced, in: bounds) {
            bubbles = settled
        } else {
            relayout()
        }
        hovered = hoveredKey.flatMap { key in bubbles.firstIndex { $0.key == key } }
        if transition != 0, let layer, window != nil {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.22
            layer.add(fade, forKey: "enter")
        }
        needsDisplay = true
    }

    private func relayout() {
        bubbles = SpaceBubbleLayout.layout(unplaced, in: bounds)
        laidOutFor = bounds.size
    }

    override func layout() {
        super.layout()
        if laidOutFor != bounds.size { relayout() }
        needsDisplay = true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let entry else { return }
        for (i, bubble) in bubbles.enumerated() {
            let lit = i == hovered || (bubble.entry.map { $0.id == highlighted && bubble.role == .item } ?? false)
            let mark = bubble.role == .item ? bubble.entry.flatMap { markState?($0) } : nil
            drawGlass(bubble, lit: lit, checked: mark?.checked == true)
            drawContent(of: bubble)
        }
        // Checkboxes last: one on a bubble's edge may reach over its neighbour
        for (i, bubble) in bubbles.enumerated() {
            guard bubble.role == .item, let item = bubble.entry, let mark = markState?(item), i == hovered || mark.checked,
                  let badge = badgeRect(for: bubble) else { continue }
            drawBadge(in: badge, color: SpaceBubbleLayout.color(for: bubble), checked: mark.checked, enabled: mark.enabled,
                      hot: i == hovered && mouse.map { badge.contains($0) } == true)
        }
        if let hovered, bubbles.indices.contains(hovered), let mouse {
            let bubble = bubbles[hovered]
            SpaceSunburstView.drawTip(SpaceSunburstView.tipLines(bubble.entry, role: bubble.role, in: entry, system: system), at: mouse, in: bounds)
        }
    }

    /// A glass bubble: clear in the middle, its colour gathering towards a bright rim. Marked:
    /// filled with full colour, a thick rim and a glow; hovered: a brighter rim and a glow.
    private func drawGlass(_ bubble: SpaceBubble, lit: Bool, checked: Bool) {
        let rect = NSRect(x: bubble.center.x - bubble.radius, y: bubble.center.y - bubble.radius,
                          width: bubble.radius * 2, height: bubble.radius * 2)
        let circle = NSBezierPath(ovalIn: rect)
        let full = SpaceBubbleLayout.color(for: bubble).withAlphaComponent(1)
        let tint = checked || bubble.role != .item ? full : (full.blended(withFraction: 0.25, of: .systemGray) ?? full)
        let rim = tint.blended(withFraction: 0.35, of: .white) ?? tint
        if checked || lit {
            NSGraphicsContext.saveGraphicsState()
            let glow = NSShadow()
            glow.shadowBlurRadius = checked ? 22 : 14
            glow.shadowColor = full.withAlphaComponent(checked ? 0.75 : 0.5)
            glow.set()
            full.withAlphaComponent(0.25).setFill()
            circle.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        let (inner, outer): (CGFloat, CGFloat) = checked ? (0.72, 1) : (lit ? (0.16, 0.58) : (0.1, 0.48))
        NSGradient(colors: [tint.withAlphaComponent(inner), tint.withAlphaComponent((inner + outer) / 2), tint.withAlphaComponent(outer)],
                   atLocations: [0, 0.7, 1], colorSpace: .sRGB)?
            .draw(in: circle, relativeCenterPosition: NSPoint(x: 0, y: 0.15))
        // A soft light on the upper part, as on glass
        let shine = NSBezierPath(ovalIn: NSRect(x: rect.minX + rect.width * 0.18, y: rect.minY + rect.height * 0.06,
                                                width: rect.width * 0.64, height: rect.height * 0.36))
        NSGradient(starting: NSColor.white.withAlphaComponent(checked ? 0.14 : 0.09), ending: NSColor.white.withAlphaComponent(0))?
            .draw(in: shine, relativeCenterPosition: .zero)
        (checked ? (rim.blended(withFraction: 0.3, of: .white) ?? rim) : rim).withAlphaComponent(checked ? 1 : (lit ? 0.95 : 0.55)).setStroke()
        circle.lineWidth = checked ? 4 : (lit ? 2 : 1.2)
        circle.stroke()
    }

    /// The item's icon, its name and size under it — as much as the bubble has room for
    /// (a small bubble: the icon only).
    private func drawContent(of bubble: SpaceBubble) {
        let r = bubble.radius
        guard r >= 9 else { return }
        let name: String
        let image: NSImage?
        switch bubble.role {
        case .item:
            name = bubble.entry?.name ?? ""
            image = bubble.entry.flatMap { iconFor?($0) }
        case .other:
            name = L("Прочее")
            image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: nil)
        case .system:
            name = L("Система")
            image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        case .free:
            name = ""
            image = nil
        }
        let showName = r >= 34, showSize = r >= 46
        let iconSide = showName ? min(72, r * 0.62) : min(40, r * 1.0)
        let nameSize: CGFloat = min(16, max(10, r / 5.5))
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 3
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingMiddle
        let nameAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: nameSize, weight: .semibold),
                                                             .foregroundColor: NSColor.white, .shadow: shadow, .paragraphStyle: style]
        let sizeAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: nameSize, weight: .semibold),
                                                             .foregroundColor: NSColor.white.withAlphaComponent(0.92), .shadow: shadow, .paragraphStyle: style]
        let lineHeight = ceil(nameSize * 1.3)
        let textHeight = (showName ? lineHeight : 0) + (showSize ? lineHeight : 0)
        let gap: CGFloat = showName ? 4 : 0
        var y = bubble.center.y - (iconSide + gap + textHeight) / 2
        if let image {
            let box = NSRect(x: bubble.center.x - iconSide / 2, y: y, width: iconSide, height: iconSide)
            if image.isTemplate {
                let tinted = NSImage(size: box.size, flipped: false) { frame in
                    image.draw(in: frame)
                    NSColor.white.withAlphaComponent(0.85).set()
                    frame.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: box.insetBy(dx: iconSide * 0.15, dy: iconSide * 0.15), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                image.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            }
        }
        y += iconSide + gap
        let width = r * 1.55
        if showName {
            (name as NSString).draw(in: NSRect(x: bubble.center.x - width / 2, y: y, width: width, height: lineHeight), withAttributes: nameAttributes)
            y += lineHeight
        }
        if showSize {
            (SpaceSunburstView.bytes(bubble.size) as NSString).draw(in: NSRect(x: bubble.center.x - width / 2, y: y, width: width, height: lineHeight),
                                                                     withAttributes: sizeAttributes)
        }
    }

    /// The checkbox badge: on the bubble's edge at the upper left (none on a bubble too small for it).
    private func badgeRect(for bubble: SpaceBubble) -> NSRect? {
        guard bubble.radius >= 18 else { return nil }
        let side: CGFloat = bubble.radius >= 60 ? 30 : 24
        let at = NSPoint(x: bubble.center.x - bubble.radius * 0.7071, y: bubble.center.y - bubble.radius * 0.7071)
        return NSRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side)
    }

    /// A round badge in the bubble's colour with a checkbox in it.
    private func drawBadge(in badge: NSRect, color: NSColor, checked: Bool, enabled: Bool, hot: Bool) {
        let disc = NSBezierPath(ovalIn: badge)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 6
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.set()
        let fill = checked ? color : (color.blended(withFraction: 0.55, of: .black) ?? color)
        fill.withAlphaComponent(enabled ? 1 : 0.6).setFill()
        disc.fill()
        NSGraphicsContext.restoreGraphicsState()
        (color.blended(withFraction: 0.4, of: .white) ?? color).withAlphaComponent(hot ? 1 : 0.8).setStroke()
        disc.lineWidth = 1.5
        disc.stroke()
        let side = badge.width * 0.5
        let box = NSRect(x: badge.midX - side / 2, y: badge.midY - side / 2, width: side, height: side)
        let square = NSBezierPath(roundedRect: box, xRadius: side * 0.25, yRadius: side * 0.25)
        if checked {
            NSColor.white.withAlphaComponent(enabled ? 1 : 0.6).setFill()
            square.fill()
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: box.minX + side * 0.22, y: box.minY + side * 0.52))
            tick.line(to: NSPoint(x: box.minX + side * 0.42, y: box.minY + side * 0.72))
            tick.line(to: NSPoint(x: box.minX + side * 0.78, y: box.minY + side * 0.3))
            tick.lineWidth = max(1.6, side * 0.14)
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            color.setStroke()
            tick.stroke()
        } else {
            NSColor.white.withAlphaComponent(hot ? 1 : 0.85).setStroke()
            square.lineWidth = 1.5
            square.stroke()
        }
    }

    /// The badge under a point (of a bubble that shows one: hovered or marked), with its item.
    private func checkHit(_ point: NSPoint) -> SpaceEntry? {
        for (i, bubble) in bubbles.enumerated().reversed() {
            guard bubble.role == .item, let item = bubble.entry, let state = markState?(item), i == hovered || state.checked,
                  let badge = badgeRect(for: bubble), badge.insetBy(dx: -3, dy: -3).contains(point) else { continue }
            return item
        }
        return nil
    }

    // MARK: Mouse

    private func hit(_ point: NSPoint) -> Int? {
        bubbles.indices.first { hypot(point.x - bubbles[$0].center.x, point.y - bubbles[$0].center.y) <= bubbles[$0].radius }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        mouse = point
        var index = hit(point)
        // On the hovered bubble's badge (it reaches out of the circle): still that bubble
        if let hovered, bubbles.indices.contains(hovered), badgeRect(for: bubbles[hovered])?.insetBy(dx: -3, dy: -3).contains(point) == true {
            index = hovered
        }
        if index != hovered {
            hovered = index
            onHover?(index.flatMap { bubbles[$0].role == .item ? bubbles[$0].entry : nil })
        } else if hovered != nil {
            needsDisplay = true
        }
        let folder = index.map { bubbles[$0].role == .item && bubbles[$0].entry?.kind == .folder } ?? false || checkHit(point) != nil
        (folder || (index == nil && canGoUp) ? NSCursor.pointingHand : NSCursor.arrow).set()
        toolTip = index == nil && canGoUp ? L("↑ Наверх") : nil
    }

    override func mouseExited(with event: NSEvent) {
        mouse = nil
        hovered = nil
        onHover?(nil)
        NSCursor.arrow.set()
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let item = checkHit(point) {
            if let state = markState?(item), state.enabled { onMark?(item, !state.checked) }
            needsDisplay = true
            return
        }
        guard let index = hit(point) else {
            if canGoUp { onUp?() }
            return
        }
        let bubble = bubbles[index]
        guard let item = bubble.entry else { return }
        if bubble.role == .item, item.kind == .folder { onOpen?(item) } else { onSelect?(item) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let index = hit(convert(event.locationInWindow, from: nil)), bubbles[index].role == .item,
              let item = bubbles[index].entry else { return nil }
        return onMenu?(item)
    }

    var debugBubbles: [SpaceBubble] { bubbles }

    #if DEBUG
    /// Scenarios: the mouse over the bubble of `name` (on its checkbox when `onCheck`); a click there when `click`.
    func debugPoint(at name: String, onCheck: Bool, click: Bool) {
        guard let index = bubbles.firstIndex(where: { $0.entry?.name == name }) else { return }
        let bubble = bubbles[index]
        let point = onCheck ? (badgeRect(for: bubble).map { NSPoint(x: $0.midX, y: $0.midY) } ?? bubble.center) : bubble.center
        mouse = point
        hovered = index
        if click, let item = checkHit(point), let state = markState?(item), state.enabled { onMark?(item, !state.checked) }
        needsDisplay = true
    }
    #endif
}
