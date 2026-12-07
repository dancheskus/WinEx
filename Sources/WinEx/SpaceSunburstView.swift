import AppKit
import QuartzCore

/// One piece of the rings: an item (or «Прочее», or a volume's extra) at `level` 1…3, from
/// `start` to `end` (radians, clockwise from the top).
struct SpaceSegment {
    enum Role: Equatable { case item, other, system, free }

    let level: Int
    let start: Double
    let end: Double
    /// nil for the volume's extras.
    let entry: SpaceEntry?
    let role: Role
    /// Its colour's index: a first-level branch's, or its own under a piece filling most of the circle.
    let branch: Int
    let isFile: Bool

    var span: Double { end - start }
    var key: String {
        switch role {
        case .item: entry.map { "\(ObjectIdentifier($0.node).hashValue)" } ?? ""
        case .other: "other-\(entry.map { ObjectIdentifier($0.node).hashValue } ?? 0)-\(level)"
        case .system: "system"
        case .free: "free"
        }
    }
}

enum SpaceSunburstLayout {
    static let levels = 3
    /// Narrower than this (radians), a piece isn't drawn.
    static let minimumSpan = 0.004
    /// A piece at least this wide (radians, ¾ of the circle) passes no colour on: its children get their own.
    static let dominantSpan = 1.5 * Double.pi

    /// The pieces for `entry` (a snapshot `levels` deep) and, at a volume's root, the space no
    /// folder accounts for (`system`) on the first ring next to the folders.
    static func segments(for entry: SpaceEntry, system: Int64 = 0) -> [SpaceSegment] {
        let total = Double(max(entry.size + max(system, 0), 1))
        var result: [SpaceSegment] = []
        // `branch`: the children get colours of their own after it (nil: from the first);
        // `inherit`: they all take this one
        func place(_ entry: SpaceEntry, level: Int, start: Double, span: Double, branch: Int? = nil, inherit: Int? = nil) {
            var angle = start
            for (i, child) in entry.children.enumerated() {
                let childSpan = entry.size > 0 ? span * Double(child.size) / Double(max(entry.size, child.size, 1)) : 0
                defer { angle += childSpan }
                guard childSpan >= minimumSpan else { continue }
                let b = inherit ?? branch.map { $0 + 1 + i } ?? i
                result.append(SpaceSegment(level: level, start: angle, end: angle + childSpan, entry: child,
                                           role: child.isOther ? .other : .item, branch: b, isFile: child.kind == .file))
                if level < levels, !child.isOther, child.kind == .folder {
                    // A piece taking most of the circle would paint everything one colour: what's in
                    // it gets colours of its own (starting past its own); otherwise its colour goes deeper
                    if childSpan >= dominantSpan {
                        place(child, level: level + 1, start: angle, span: childSpan, branch: b)
                    } else {
                        place(child, level: level + 1, start: angle, span: childSpan, inherit: b)
                    }
                }
            }
        }
        let foldersSpan = 2 * Double.pi * Double(entry.size) / total
        place(entry, level: 1, start: 0, span: foldersSpan)
        if system > 0 {
            result.append(SpaceSegment(level: 1, start: foldersSpan, end: 2 * Double.pi, entry: nil, role: .system, branch: -1, isFile: false))
        }
        return result
    }

    /// `name` (or a shortened form) whose box, centred on `point` (from the centre, flipped), lies
    /// wholly inside the piece from `start` to `end` between the radii; nil if none fits.
    static func fittingLabel(_ name: String, attributes: [NSAttributedString.Key: Any], at point: NSPoint,
                             inner: CGFloat, outer: CGFloat, start: Double, end: Double) -> (String, NSSize)? {
        func fits(_ size: NSSize) -> Bool {
            let w = size.width / 2 + 4, h = size.height / 2 + 2
            for fx in [-1.0, -0.5, 0, 0.5, 1.0] as [CGFloat] {
                for fy in [-1.0, 0, 1.0] as [CGFloat] where fx.magnitude == 1 || fy != 0 {
                    if !inside(NSPoint(x: point.x + fx * w, y: point.y + fy * h), inner: inner, outer: outer, start: start, end: end) { return false }
                }
            }
            return true
        }
        var characters = Array(name)
        var shown = name
        while true {
            let size = (shown as NSString).size(withAttributes: attributes)
            if fits(size) { return (shown, size) }
            guard characters.count > 6 else { return nil }
            characters.remove(at: characters.count / 2)
            shown = String(characters.prefix(characters.count / 2)) + "…" + String(characters.suffix(characters.count - characters.count / 2))
        }
    }

    /// A point (from the centre, flipped view) is in the piece from `start` to `end` (clockwise from the top) between the radii.
    static func inside(_ point: NSPoint, inner: CGFloat, outer: CGFloat, start: Double, end: Double) -> Bool {
        let distance = hypot(point.x, point.y)
        guard distance >= inner, distance <= outer else { return false }
        var angle = atan2(Double(point.x), Double(-point.y))
        if angle < 0 { angle += 2 * .pi }
        return angle >= start && angle <= end
    }

    static let palette: [NSColor] = [.systemBlue, .systemPurple, .systemPink, .systemOrange, .systemGreen, .systemTeal,
                                     .systemIndigo, .systemRed, .systemYellow, .systemMint, .systemCyan, .systemBrown]

    /// By branch: each first-level item its own hue, deeper ones lighter, files muted.
    static func color(for segment: SpaceSegment) -> NSColor {
        switch segment.role {
        case .system: return NSColor.systemGray.withAlphaComponent(0.45)
        case .free: return NSColor.quaternaryLabelColor
        case .other: return NSColor.systemGray.withAlphaComponent(segment.level == 1 ? 0.55 : 0.35)
        case .item: break
        }
        var color = palette[((segment.branch % palette.count) + palette.count) % palette.count]
        if segment.isFile { color = color.blended(withFraction: 0.45, of: .systemGray) ?? color }
        let alpha: CGFloat = [1.0, 0.92, 0.68, 0.48][min(segment.level, 3)]
        return color.withAlphaComponent(alpha)
    }
}

/// The rings: the folder in the middle (name, size), what's in it around it, three levels deep,
/// coloured by branch. Hover shows a tip and lights the piece; a click on a folder goes in, on
/// the middle goes up; a right click asks for the item's menu.
final class SpaceSunburstView: NSView {
    var onOpen: ((SpaceEntry) -> Void)?
    var onUp: (() -> Void)?
    var onSelect: ((SpaceEntry) -> Void)?
    var onHover: ((SpaceEntry?) -> Void)?
    var onMenu: ((SpaceEntry) -> NSMenu?)?
    /// Whether the middle can go up (not at the analysed folder).
    var canGoUp = false

    private(set) var entry: SpaceEntry?
    private var segments: [SpaceSegment] = []
    /// Space a volume uses that no folder accounts for; its free space.
    private var system: Int64 = 0
    private var free: Int64?
    /// Lit from outside (the list's hovered row).
    var highlighted: ObjectIdentifier? { didSet { if oldValue != highlighted { needsDisplay = true } } }
    private var hovered: SpaceSegment? { didSet { needsDisplay = true } }
    private var hoveredCenter = false { didSet { if oldValue != hoveredCenter { needsDisplay = true } } }
    private var mouse: NSPoint?
    /// While pieces move to new sizes: where they were.
    private var previous: [String: (Double, Double)] = [:]
    private var morph: Double = 1
    private var morphTimer: Timer?
    private var transitioning = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Shows `entry` (a snapshot three levels deep). `transition`: entering a folder (+1) or
    /// leaving one (−1) animates; 0 moves the pieces to their new sizes.
    func show(_ entry: SpaceEntry, system: Int64 = 0, free: Int64? = nil, transition: Int = 0) {
        let old = segments
        let image = transition != 0 && window != nil && !old.isEmpty ? snapshotImage() : nil
        self.entry = entry
        self.system = system
        self.free = free
        segments = SpaceSunburstLayout.segments(for: entry, system: system)
        if let hovered, let fresh = segments.first(where: { $0.key == hovered.key }) { self.hovered = fresh } else { hovered = nil }
        if transition != 0, let image {
            animateTransition(from: image, entering: transition > 0)
        } else if transition == 0, !old.isEmpty, window != nil {
            let moved = Dictionary(old.map { ($0.key, ($0.start, $0.end)) }, uniquingKeysWith: { a, _ in a })
            if segments.contains(where: { s in moved[s.key].map { abs($0.0 - s.start) + abs($0.1 - s.end) > 0.01 } ?? false }) {
                previous = moved
                startMorph()
            }
        }
        needsDisplay = true
    }

    // MARK: Geometry

    private var center: NSPoint { NSPoint(x: bounds.midX, y: bounds.midY) }
    private var outerRadius: CGFloat { max(40, min(bounds.width, bounds.height) / 2 - 14) }
    private var innerRadius: CGFloat { outerRadius * 0.32 }
    private var ringWidth: CGFloat { (outerRadius - innerRadius) / CGFloat(SpaceSunburstLayout.levels) }

    private func radii(_ level: Int) -> (CGFloat, CGFloat) {
        let inner = innerRadius + CGFloat(level - 1) * ringWidth + 1.5
        return (inner, inner + ringWidth - 1.5)
    }

    /// The piece under a point (nil: none; the middle is reported apart).
    private func hit(_ point: NSPoint) -> (segment: SpaceSegment?, center: Bool) {
        let dx = point.x - center.x, dy = point.y - center.y
        let distance = hypot(dx, dy)
        if distance <= innerRadius { return (nil, true) }
        guard distance <= outerRadius else { return (nil, false) }
        let level = Int((distance - innerRadius) / ringWidth) + 1
        // Clockwise from the top in a flipped view
        var angle = atan2(Double(dx), Double(-dy))
        if angle < 0 { angle += 2 * .pi }
        return (segments.first { $0.level == level && angle >= $0.start && angle < $0.end }, false)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let entry, !transitioning else { return }
        let path = NSBezierPath()
        for segment in segments {
            var start = segment.start, end = segment.end
            if morph < 1, let before = previous[segment.key] {
                start = before.0 + (start - before.0) * morph
                end = before.1 + (end - before.1) * morph
            } else if morph < 1 {
                end = start + (end - start) * morph
            }
            let (r0, r1) = radii(segment.level)
            path.removeAllPoints()
            appendArc(to: path, from: start, to: end, inner: r0, outer: r1)
            var color = SpaceSunburstLayout.color(for: segment)
            let lit = segment.key == hovered?.key || (segment.entry.map { ObjectIdentifier($0.node) == highlighted && !$0.isOther } ?? false)
            if lit { color = color.withAlphaComponent(1).blended(withFraction: 0.25, of: .white) ?? color }
            color.setFill()
            path.fill()
            NSColor.windowBackgroundColor.withAlphaComponent(0.9).setStroke()
            path.lineWidth = 1
            path.stroke()
            if lit {
                NSColor.labelColor.withAlphaComponent(0.6).setStroke()
                path.lineWidth = 1.5
                path.stroke()
            }
        }
        drawLabels()
        drawCenter(entry)
        drawTip()
    }

    private func appendArc(to path: NSBezierPath, from start: Double, to end: Double, inner: CGFloat, outer: CGFloat) {
        // Angles clockwise from the top → AppKit degrees in a flipped view
        let a0 = CGFloat(start * 180 / .pi) - 90, a1 = CGFloat(end * 180 / .pi) - 90
        if end - start >= 2 * .pi - 0.0001 {
            path.appendArc(withCenter: center, radius: outer, startAngle: 0, endAngle: 360)
            path.close()
            path.appendArc(withCenter: center, radius: inner, startAngle: 360, endAngle: 0, clockwise: true)
            path.close()
            path.windingRule = .evenOdd
            return
        }
        path.appendArc(withCenter: center, radius: outer, startAngle: a0, endAngle: a1)
        path.appendArc(withCenter: center, radius: inner, startAngle: a1, endAngle: a0, clockwise: true)
        path.close()
    }

    private func drawLabels() {
        guard morph >= 1 else { return }
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        for segment in segments where segment.level == 1 && segment.role != .free {
            let (r0, r1) = radii(1)
            let mid = (r0 + r1) / 2
            let name = segment.entry?.name ?? (segment.role == .system ? L("Система") : "")
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white,
                                                              .shadow: { let s = NSShadow(); s.shadowBlurRadius = 2; s.shadowColor = NSColor.black.withAlphaComponent(0.5); return s }()]
            let angle = (segment.start + segment.end) / 2
            let point = NSPoint(x: center.x + mid * CGFloat(sin(angle)), y: center.y - mid * CGFloat(cos(angle)))
            // Shown only whole inside its own piece: a long name is shortened in the middle, and
            // left out when even a short form doesn't fit
            guard let (shown, size) = SpaceSunburstLayout.fittingLabel(name, attributes: attributes, at: NSPoint(x: point.x - center.x, y: point.y - center.y),
                                                                        inner: r0, outer: r1, start: segment.start, end: segment.end) else { continue }
            (shown as NSString).draw(at: NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2), withAttributes: attributes)
        }
    }

    private func drawCenter(_ entry: SpaceEntry) {
        let disc = NSBezierPath(ovalIn: NSRect(x: center.x - innerRadius + 2, y: center.y - innerRadius + 2,
                                               width: innerRadius * 2 - 4, height: innerRadius * 2 - 4))
        (hoveredCenter && canGoUp ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.18) : NSColor.controlBackgroundColor).setFill()
        disc.fill()
        NSColor.separatorColor.setStroke()
        disc.stroke()
        let width = innerRadius * 1.6
        var lines: [(String, NSFont, NSColor)] = [
            (entry.name, .systemFont(ofSize: 12, weight: .semibold), .labelColor),
            (Self.bytes(entry.size + max(system, 0)), .systemFont(ofSize: min(22, max(13, innerRadius / 3.2)), weight: .bold), .labelColor),
        ]
        if let free { lines.append((L("%@ свободно", Self.bytes(free)), .systemFont(ofSize: 11), .secondaryLabelColor)) }
        else if entry.items > 0 { lines.append((L("%@ объектов", Self.count(entry.items)), .systemFont(ofSize: 11), .secondaryLabelColor)) }
        if hoveredCenter && canGoUp { lines.append((L("↑ Наверх"), .systemFont(ofSize: 11), .controlAccentColor)) }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingMiddle
        let heights = lines.map { ceil($0.1.ascender - $0.1.descender) + 2 }
        var y = center.y - heights.reduce(0, +) / 2
        for (line, height) in zip(lines, heights) {
            (line.0 as NSString).draw(in: NSRect(x: center.x - width / 2, y: y, width: width, height: height),
                                      withAttributes: [.font: line.1, .foregroundColor: line.2, .paragraphStyle: style])
            y += height
        }
    }

    /// The hovered piece's tip, by the mouse.
    private func drawTip() {
        guard let hovered, let mouse, morph >= 1, let entry else { return }
        let lines = Self.tipLines(hovered.entry, role: hovered.role, in: entry, system: system)
        Self.drawTip(lines, at: mouse, in: bounds)
    }

    /// What the tip says about `item` (a piece of `parent`'s picture).
    static func tipLines(_ item: SpaceEntry?, role: SpaceSegment.Role, in parent: SpaceEntry, system: Int64) -> [String] {
        switch role {
        case .system:
            return [L("Система и недоступное"), bytes(system), L("Занято на диске, но не найдено в папках: системные данные, снимки, папки без доступа.")]
        case .free: return []
        case .other:
            guard let item else { return [] }
            return [L("Прочее"), L("%@ · %@ мелких объектов", bytes(item.size), count(item.otherCount))]
        case .item:
            guard let item else { return [] }
            var lines = [item.name, bytes(item.size) + (item.kind != .file ? " · " + L("%@ объектов", count(item.items)) : "")]
            let total = parent.size + max(system, 0)
            if total > 0 { lines.append(L("%@ от «%@»", percent(Double(item.size) / Double(total)), parent.name)) }
            if item.modified > Date(timeIntervalSince1970: 0) {
                lines.append(L("Изменён: %@", DateFormatter.localizedString(from: item.modified, dateStyle: .medium, timeStyle: .short)))
            }
            if item.denied { lines.append(L("Нет доступа к содержимому")) }
            return lines
        }
    }

    /// A tip box with `lines` (the first one bold) by the mouse, kept inside `bounds` (a flipped view).
    static func drawTip(_ lines: [String], at mouse: NSPoint, in bounds: NSRect) {
        guard !lines.isEmpty else { return }
        // Dark glass, the same over the rings and the bubbles
        let title: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white]
        let body: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.white.withAlphaComponent(0.72)]
        let maxWidth: CGFloat = 280
        let sizes = lines.enumerated().map { i, line in
            (line as NSString).boundingRect(with: NSSize(width: maxWidth, height: 200), options: [.usesLineFragmentOrigin],
                                            attributes: i == 0 ? title : body).size
        }
        let spacing: CGFloat = 4
        let width = min(maxWidth, sizes.map(\.width).max() ?? 0) + 28
        let height = sizes.map { ceil($0.height) + spacing }.reduce(0, +) - spacing + 22
        var origin = NSPoint(x: mouse.x + 18, y: mouse.y + 14)
        if origin.x + width > bounds.maxX - 4 { origin.x = mouse.x - width - 14 }
        if origin.y + height > bounds.maxY - 4 { origin.y = mouse.y - height - 12 }
        origin.x = max(4, origin.x); origin.y = max(4, origin.y)
        let box = NSRect(origin: origin, size: NSSize(width: width, height: height))
        let shape = NSBezierPath(roundedRect: box, xRadius: 12, yRadius: 12)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 16
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.4)
        shadow.set()
        NSColor(white: 0.14, alpha: 0.92).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.14).setStroke()
        shape.lineWidth = 1
        shape.stroke()
        var y = box.minY + 11
        for (i, line) in lines.enumerated() {
            let rect = NSRect(x: box.minX + 14, y: y, width: width - 28, height: ceil(sizes[i].height) + 1)
            (line as NSString).draw(with: rect, options: [.usesLineFragmentOrigin], attributes: i == 0 ? title : body)
            y += ceil(sizes[i].height) + spacing
        }
    }

    // MARK: Animation

    private func startMorph() {
        morph = 0
        morphTimer?.invalidate()
        let started = Date()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let t = min(1, Date().timeIntervalSince(started) / 0.3)
                self.morph = 1 - pow(1 - t, 3)
                self.needsDisplay = true
                if t >= 1 { timer.invalidate(); self.previous = [:] }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        morphTimer = timer
    }

    private func snapshotImage() -> NSImage? {
        guard bounds.width > 0, bounds.height > 0, let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        let saved = (hovered, mouse)
        hovered = nil
        cacheDisplay(in: bounds, to: rep)
        (hovered, mouse) = saved
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }

    /// The old picture grows (going in) or shrinks (going out) and fades; the new one comes up
    /// from the other size.
    private func animateTransition(from oldImage: NSImage, entering: Bool) {
        guard let layer, let newImage = { () -> NSImage? in morph = 1; return snapshotImage() }() else { return }
        transitioning = true
        needsDisplay = true
        func overlay(_ image: NSImage, from: CGFloat, to: CGFloat, fadeIn: Bool) -> CALayer {
            let sub = CALayer()
            sub.frame = layer.bounds
            sub.contents = image
            sub.contentsGravity = .resize
            layer.addSublayer(sub)
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = from
            scale.toValue = to
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = fadeIn ? 0 : 1
            fade.toValue = fadeIn ? 1 : 0
            let group = CAAnimationGroup()
            group.animations = [scale, fade]
            group.duration = 0.28
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            sub.opacity = fadeIn ? 1 : 0
            sub.add(group, forKey: "move")
            return sub
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.layer?.sublayers?.filter { $0.contents != nil }.forEach { $0.removeFromSuperlayer() }
                self.transitioning = false
                self.needsDisplay = true
            }
        }
        _ = overlay(oldImage, from: 1, to: entering ? 1.35 : 0.7, fadeIn: false)
        _ = overlay(newImage, from: entering ? 0.6 : 1.3, to: 1, fadeIn: true)
        CATransaction.commit()
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let (segment, inCenter) = hit(point)
        mouse = point
        hoveredCenter = inCenter
        if segment?.key != hovered?.key {
            hovered = segment
            onHover?(segment?.role == .item ? segment?.entry : nil)
        } else if hovered != nil {
            needsDisplay = true
        }
        if inCenter && canGoUp || segment?.entry.map({ $0.kind == .folder && !$0.isOther }) == true {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        mouse = nil
        hovered = nil
        hoveredCenter = false
        onHover?(nil)
        NSCursor.arrow.set()
    }

    override func mouseUp(with event: NSEvent) {
        let (segment, inCenter) = hit(convert(event.locationInWindow, from: nil))
        if inCenter {
            if canGoUp { onUp?() }
            return
        }
        guard let segment, let item = segment.entry else { return }
        if segment.role == .item, item.kind == .folder { onOpen?(item) } else { onSelect?(item) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let segment = hit(convert(event.locationInWindow, from: nil)).segment, segment.role == .item, let item = segment.entry else { return nil }
        return onMenu?(item)
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    // MARK: Formatting

    static func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }

    static func count(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func percent(_ value: Double) -> String {
        value < 0.001 ? "<0,1 %" : String(format: "%.1f %%", value * 100).replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ",")
    }
}
