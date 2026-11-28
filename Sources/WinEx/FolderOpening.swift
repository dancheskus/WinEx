import AppKit

/// An image view that takes no drops. AppKit's NSImageView registers itself for pictures and
/// promised files even when it can't be edited, so an icon over a folder caught a drag of files
/// meant for that folder (and refused it): the folder never saw it. Editable ones still take drops.
class PlainImageView: NSImageView {
    override func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {
        guard isEditable else { return }
        super.registerForDraggedTypes(newTypes)
    }

    override var isEditable: Bool {
        didSet { if !isEditable { unregisterDraggedTypes() } }
    }
}

/// A folder files are dragged over opens a little, as in Finder: its front tilts forward on its
/// bottom edge, showing the back (darker) and, in a folder with something in it, the sheet of
/// paper its picture has — which stays where it is; when the drag leaves, it
/// closes again. Laid over the folder's picture (the same image, the same place); takes no clicks.
final class OpenFolderView: NSView {
    private static let angle: CGFloat = 0.4
    private static let duration: CFTimeInterval = 0.18

    /// A folder's picture taken apart: its front alone (cut out by its colour, its rounded top
    /// corners and their soft edges kept, nothing of the back or the shadow around it), and the back
    /// with the front's top edge filled in with the back's colour (behind the front the back goes
    /// straight on). Where they are, as fractions of the picture, y from the top. Measured on the
    /// picture itself: folders differ (colours, tags, symbols); nil when it isn't a folder's
    /// two-coloured picture (a custom icon).
    struct Parts {
        var frontTop: CGFloat
        var bottom: CGFloat
        var left: CGFloat
        var right: CGFloat
        var front: CGImage
        var back: CGImage
        /// Where the back darkens (all of it but the sheet).
        var shade: CGImage

        init?(of image: NSImage, pixels: Int) {
            let n = min(max(pixels, 128), 512)   // (smaller, the parts are too few pixels to tell apart)
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            image.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
            NSGraphicsContext.restoreGraphicsState()

            typealias Color = (r: Float, g: Float, b: Float, a: Float)
            // (Rows from the top, as the bitmap keeps them; colours without their alpha multiplied in)
            func color(_ x: Int, _ y: Int) -> Color {
                let i = (y * n + x) * 4
                let a = Float(data[i + 3]) / 255
                guard a > 0 else { return (0, 0, 0, 0) }
                return (Float(data[i]) / 255 / a, Float(data[i + 1]) / 255 / a, Float(data[i + 2]) / 255 / a, a)
            }
            func distance(_ p: Color, _ q: Color) -> Float { abs(p.r - q.r) + abs(p.g - q.g) + abs(p.b - q.b) }
            func opaque(_ x: Int, _ y: Int) -> Bool { color(x, y).a > 0.5 }

            // Down the right part (the tab is on the left): the back, then the front
            let x = n * 4 / 5
            guard let top = (0..<n / 2).first(where: { opaque(x, $0) }) else { return nil }
            let backColor = color(x, top + max(2, n / 40)), frontColor = color(x, n * 55 / 100)
            let full = distance(frontColor, backColor)
            // A folder with something in it shows a sheet of paper over its front's edge: white,
            // where the front is coloured — told apart by how coloured a pixel is (not for a grey
            // folder, whose front isn't coloured either)
            func saturation(_ c: Color) -> Float { max(c.r, c.g, c.b) - min(c.r, c.g, c.b) }
            let frontSaturation = saturation(frontColor)
            func coloured(_ c: Color) -> Float {
                frontSaturation > 0.15 ? min(1, max(0, (saturation(c) / frontSaturation - 0.3) / 0.3)) : 1
            }
            guard full > 0.15, backColor.a > 0.9, frontColor.a > 0.9,
                  // (the front from there on down — not the single soft row where the sheet's top
                  // meets the back)
                  let edge = ((top + max(2, n / 40))..<(n * 6 / 10)).first(where: { y in
                      (y...(y + max(2, n / 48))).allSatisfy { let c = color(x, $0); return distance(c, backColor) > full / 2 && coloured(c) > 0.5 }
                  }),
                  let bottom = (n / 2..<n).last(where: { opaque(n / 2, $0) }) else { return nil }
            let row = min(edge + n / 7, bottom)
            guard let left = (0..<n).first(where: { opaque($0, row) }), let right = (0..<n).last(where: { opaque($0, row) }) else { return nil }
            // How much of the front a pixel is: 1 its colour (as it is near its top edge: it's lighter
            // there), 0 the back's or the sheet's (which stays where it is); nothing beside the
            // back's sides (the shadow around the picture)
            let edgeColor = color(x, min(edge + max(3, n / 25), bottom))
            func frontShare(_ c: Color, _ x: Int) -> Float {
                guard x >= left, x <= right else { return 0 }
                let toBack = distance(c, backColor), toFront = distance(c, edgeColor)
                return min(1, max(0, (toBack / max(toBack + toFront, 0.001) - 0.35) / 0.3)) * coloured(c)
            }

            let band = max(0, edge - 3)...min(n - 1, edge + n * 9 / 100)
            // A folder with something in it: its sheet of paper shows over the front's edge — in
            // which columns, and its colour just above the edge
            let sheetRow = max(top, edge - max(2, n / 50))
            let sheet: [Color?] = (0..<n).map { x in
                let c = color(x, sheetRow)
                return frontSaturation > 0.15 && c.a > 0.9 && distance(c, backColor) > full * 0.6 && coloured(c) < 0.2 ? c : nil
            }
            let count = n * n * 4
            let frontData = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
            let backData = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
            defer { frontData.deallocate(); backData.deallocate() }
            frontData.initialize(from: data, count: count)
            backData.initialize(from: data, count: count)
            for y in 0...bottom {
                for x in 0..<n {
                    let i = (y * n + x) * 4
                    let inBand = y <= band.upperBound
                    let t: Float = y < band.lowerBound ? 0 : inBand ? frontShare(color(x, y), x) : 1
                    if inBand { for k in 0..<4 { frontData[i + k] = UInt8(Float(frontData[i + k]) * t) } }
                    // The back: the front's part becomes what's behind it — the sheet going on down
                    // where there is one, the back's colour beside it (only between the back's sides)
                    guard y >= band.lowerBound, x >= left, x <= right, t > 0 else { continue }
                    let c = color(x, y), behind = sheet[x] ?? backColor
                    let u = inBand ? min(1, t * 2) : 1   // (the front's soft rim too)
                    let mixed = [c.r + (behind.r - c.r) * u, c.g + (behind.g - c.g) * u, c.b + (behind.b - c.b) * u]
                    let a = inBand ? c.a + (1 - c.a) * u : c.a   // (below, the front's own outline)
                    for k in 0..<3 { backData[i + k] = UInt8(min(255, max(0, mixed[k] * a * 255))) }
                    backData[i + 3] = UInt8(min(255, a * 255))
                }
            }
            // Where the back darkens as the folder opens: not on the sheet, which stays white
            let shadeData = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
            defer { shadeData.deallocate() }
            for p in 0..<(n * n) {
                let i = p * 4
                let a = Float(backData[i + 3]) / 255
                let c: Color = a > 0 ? (Float(backData[i]) / 255 / a, Float(backData[i + 1]) / 255 / a, Float(backData[i + 2]) / 255 / a, a) : (0, 0, 0, 0)
                let alpha = UInt8(Float(backData[i + 3]) * (frontSaturation > 0.15 ? coloured(c) : 1))
                for k in 0..<4 { shadeData[i + k] = alpha }
            }
            func picture(_ bytes: UnsafeMutablePointer<UInt8>) -> CGImage? {
                CGContext(data: bytes, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
            }
            guard let front = picture(frontData), let back = picture(backData), let shade = picture(shadeData) else { return nil }
            let side = CGFloat(n)
            self.front = front
            self.back = back
            self.shade = shade
            frontTop = CGFloat(edge) / side
            self.bottom = CGFloat(bottom + 1) / side
            self.left = CGFloat(left) / side
            self.right = CGFloat(right + 1) / side
        }
    }

    private let front = CALayer()
    private let shade = CALayer()
    private var closing = false

    /// Opens over `picture` (in `parent`'s coordinates, the rect `image` is drawn in); nil when the
    /// picture isn't a folder's that can open (a custom icon).
    init?(image: NSImage, picture: NSRect, in parent: NSView) {
        let scale = parent.window?.backingScaleFactor ?? 2
        guard let parts = Parts(of: image, pixels: Int((max(picture.width, picture.height) * scale).rounded(.up))) else { return nil }
        super.init(frame: picture)
        layer = CALayer()
        wantsLayer = true
        let w = picture.width, h = picture.height
        let bounds = CGRect(origin: .zero, size: picture.size)
        // (Layer coordinates: y from the bottom)
        let hinge = h * (1 - parts.bottom)
        // (A layer of its own, centred: a view's layer turns around its corner, so the perspective
        // would lean the folder sideways)
        let root = CALayer()
        root.frame = bounds
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / max(h * 5, 1)
        root.sublayerTransform = perspective
        layer?.addSublayer(root)

        // Behind: the back, darker as it opens
        let back = CALayer()
        back.frame = bounds
        back.contents = parts.back
        back.contentsGravity = .resize
        shade.frame = bounds
        shade.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor
        let mask = CALayer()
        mask.frame = bounds
        mask.contents = parts.shade
        mask.contentsGravity = .resize
        shade.mask = mask
        back.addSublayer(shade)
        // (Under the perspective the layers are sorted by depth: the back a little further back, or
        // it may end up over the front)
        back.zPosition = -2
        root.addSublayer(back)

        // The front, turning on its bottom edge
        front.contents = parts.front
        front.contentsGravity = .resize
        front.bounds = bounds
        front.anchorPoint = CGPoint(x: 0.5, y: hinge / h)
        front.position = CGPoint(x: w / 2, y: hinge)
        root.addSublayer(front)

        parent.addSubview(self)
        animate(to: CATransform3DMakeRotation(Self.angle, 1, 0, 0), from: CATransform3DIdentity, shade: (0, 1))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Closes (the front turns back up) and goes away.
    func close() {
        guard !closing else { return }
        closing = true
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated { self?.removeFromSuperview() }
        }
        animate(to: CATransform3DIdentity, from: front.presentation()?.transform ?? front.transform,
                shade: (shade.presentation()?.opacity ?? shade.opacity, 0))
        CATransaction.commit()
    }

    /// Gone at once (the item is reused, or shows something else).
    func remove() {
        closing = true
        removeFromSuperview()
    }

    private func animate(to target: CATransform3D, from start: CATransform3D, shade fade: (Float, Float)) {
        let turn = CABasicAnimation(keyPath: "transform")
        turn.fromValue = NSValue(caTransform3D: start)
        turn.toValue = NSValue(caTransform3D: target)
        let darken = CABasicAnimation(keyPath: "opacity")
        darken.fromValue = fade.0
        darken.toValue = fade.1
        for animation in [turn, darken] {
            animation.duration = Self.duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        front.transform = target
        shade.opacity = fade.1
        CATransaction.commit()
        front.add(turn, forKey: "open")
        shade.add(darken, forKey: "open")
    }
}
