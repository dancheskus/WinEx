import AppKit
import QuartzCore
import UniformTypeIdentifiers

/// Finder's launch animation: an app opened from its icon sends a translucent copy of the
/// icon growing out of it and fading away. Played over everything, never in the way of the mouse.
@MainActor
enum LaunchZoom {
    /// How much bigger the copy ends, and how long it takes.
    static let scale: CGFloat = 2.6
    static let duration: CFTimeInterval = 0.4

    /// Windows still playing (kept until their animation ends).
    private static var playing: [NSWindow] = []

    /// An app (an alias of one included): the only thing Finder zooms when opening.
    static func launches(_ url: URL) -> Bool {
        let target = FileCommands.resolved(url)
        guard target.pathExtension.lowercased() == "app" else {
            let type = (try? target.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            return type?.conforms(to: .applicationBundle) ?? false
        }
        return true
    }

    /// Plays the zoom out of `rect` (on screen, where `image` is drawn).
    static func play(_ image: NSImage, from rect: NSRect) {
        guard rect.width > 1, rect.height > 1, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let end = NSRect(x: rect.midX - rect.width * scale / 2, y: rect.midY - rect.height * scale / 2,
                         width: rect.width * scale, height: rect.height * scale).integral
        let window = NSWindow(contentRect: end, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        window.animationBehavior = .none

        let view = NSView(frame: NSRect(origin: .zero, size: end.size))
        view.wantsLayer = true
        window.contentView = view
        let layer = CALayer()
        // Starts exactly over the icon, at its size, and grows around its centre
        layer.bounds = NSRect(origin: .zero, size: rect.size)
        layer.position = CGPoint(x: end.width / 2, y: end.height / 2)
        layer.contentsGravity = .resizeAspect
        layer.contentsScale = window.backingScaleFactor
        layer.contents = image.layerContents(forContentsScale: window.backingScaleFactor)
        layer.opacity = 0
        view.layer?.addSublayer(layer)

        playing.append(window)
        window.orderFrontRegardless()

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            window.orderOut(nil)
            playing.removeAll { $0 === window }
        }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 1
        grow.toValue = scale
        grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.75
        fade.toValue = 0
        fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = duration
        group.isRemovedOnCompletion = false
        group.fillMode = .forwards
        layer.add(group, forKey: "launch")
        CATransaction.commit()
    }
}
