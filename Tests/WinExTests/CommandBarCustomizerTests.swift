import AppKit
import Testing
@testable import WinEx

@MainActor
struct CommandBarCustomizerTests {
    /// The default set (the widest part) and the commands fit in the window with its margins.
    @Test func everythingFitsWithMarginsOnBothSides() throws {
        let window = CommandBarCustomizer(onClose: {})
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let stack = try #require(content.subviews.first as? NSStackView)
        for view in stack.arrangedSubviews {
            #expect(view.frame.minX >= 18, "\(type(of: view))")
            #expect(view.frame.maxX <= content.bounds.width - 18, "\(type(of: view)) \(view.frame) in \(content.bounds.width)")
        }
        #expect(all(content).contains { "\(type(of: $0))" == "DefaultSetView" })
    }
}
