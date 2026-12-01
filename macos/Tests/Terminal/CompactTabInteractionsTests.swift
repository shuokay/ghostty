import AppKit
import Testing
@testable import Ghostty

@MainActor
struct CompactTabInteractionsTests {
    @Test func backgroundTabKeepsItsIdentityAcrossMenuActions() throws {
        let identifier = UUID().uuidString
        let windows = ["A", "B", "C", "Destination"].map { title in
            let window = CompactTerminalWindow(contentRect: NSRect(x: 50, y: 50, width: 540, height: 260),
                                               styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.tabbingIdentifier = identifier
            // First presentation can automatically join another preferred window.
            window.tabbingMode = .disallowed
            window.title = title
            window.orderBack(nil)
            return window
        }
        defer { for window in windows { window.close() } }
        for window in windows { window.tabbingMode = .preferred }
        let first = windows[0], clicked = windows[1], third = windows[2], destination = windows[3]
        first.addTabbedWindow(clicked, ordered: .above)
        clicked.addTabbedWindow(third, ordered: .above)
        first.tabGroup?.selectedWindow = first
        try #require(first.tabGroup?.windows == [first, clicked, third])
        try #require((destination.tabGroup?.windows ?? [destination]) == [destination])
        let original = first.frame
        first.setFrame(NSRect(x: original.minX + 18, y: original.minY + 12,
                              width: original.width - 40, height: original.height - 18), display: false)
        let sourceFrame = first.frame
        let destinationFrame = destination.frame

        @MainActor func perform(_ title: String, in host: CompactTerminalWindow, submenu: String? = nil) throws {
            let root = CompactTabInteractions.menu(for: clicked, in: host)
            let menu: NSMenu
            if let submenu {
                menu = try #require(root.item(withTitle: submenu)?.submenu)
            } else {
                menu = root
            }
            let item = try #require(menu.item(withTitle: title))
            try #require(item.isEnabled)
            menu.performActionForItem(at: menu.index(of: item))
        }

        try perform("Blue", in: first, submenu: "Tab Color")
        #expect(first.tabColor == .none)
        #expect(clicked.tabColor == .blue)
        try perform("Move Tab Right", in: first)
        #expect(first.tabGroup?.windows == [first, third, clicked])
        #expect(first.tabGroup?.selectedWindow === first)
        #expect(first.frame == sourceFrame)
        try perform("Move Tab Left", in: first)
        #expect(first.tabGroup?.windows == [first, clicked, third])
        try perform(destination.title, in: first, submenu: "Move Tab to Window")
        #expect(first.tabGroup?.windows == [first, third])
        #expect(destination.tabGroup?.windows == [destination, clicked])
        #expect(destination.tabGroup?.selectedWindow === clicked)
        #expect(first.frame == sourceFrame)
        #expect(clicked.frame == destinationFrame)
        try perform("Move Tab to New Window", in: clicked)
        #expect((clicked.tabGroup?.windows ?? [clicked]) == [clicked])
        #expect((destination.tabGroup?.windows ?? [destination]) == [destination])
        let single = CompactTabInteractions.menu(for: clicked, in: clicked)
        #expect(single.item(withTitle: "Move Tab to New Window")?.isEnabled == false)
        #expect(clicked.tabColor == .blue)
    }
}
