import AppKit
import SwiftUI
import Testing
@testable import Ghostty

@MainActor
struct CompactTabStripTests {
    /// Retain the hidden windows' previously displayed controls, too. A single
    /// OSC title from a background shell must update just its one visible tab.
    @Test func backgroundTitleChangesOneControlAcrossEightVisitedWindows() throws {
        let groupID = UUID().uuidString
        let windows = (0..<8).map { index in
            let window = CompactTerminalWindow(contentRect: NSRect(x: 20, y: 20, width: 710, height: 360),
                                               styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.tabbingIdentifier = groupID
            window.tabbingMode = .preferred
            window.title = "Compact \(index)"
            let container = TerminalViewContainer { EmptyView() }
            window.contentView = container
            window.install(in: container)
            return window
        }
        defer { for window in windows { window.close() } }
        let first = windows[0]
        first.orderBack(nil)
        for window in windows.dropFirst() { first.addTabbedWindow(window, ordered: .above) }
        let group = try #require(first.tabGroup)
        #expect(group.windows.count == 8)
        for member in windows { first.activateCompactTab(member, keyboard: false) }
        let front = try #require(group.selectedWindow)
        let background = try #require(windows.first(where: { $0 !== front }))

        let controls = windows.flatMap { window in
            descendants(of: window.contentView, type: CompactTabButton.self)
        }
        let visible = descendants(of: front.contentView, type: CompactTabButton.self)
        #expect(controls.count == 64)
        #expect(visible.count == 8)
        #expect(visible.filter { $0.state == .on }.map(\.sessionWindow) == [front])
        #expect(visible.allSatisfy { $0.bounds.width == 175 && $0.bounds.height == 24 })
        let edited = try #require(visible.first(where: { $0.sessionWindow === background }))
        var updates: [ObjectIdentifier] = []
        let observations = controls.map { button in
            button.observe(\.title, options: [.new]) { sender, _ in updates.append(ObjectIdentifier(sender)) }
        }
        withExtendedLifetime(observations) {
            background.title = "~/projects/live/updated-from-background"
        }
        #expect(updates == [ObjectIdentifier(edited)])
        #expect(edited.title == background.title)
        #expect(edited.toolTip == background.title)
        #expect(front === group.selectedWindow)
        #expect(visible.filter { $0.state == .on }.map(\.sessionWindow) == [front])
    }

    @Test func movingTheSelectedSingleWindowRefreshesItsVisibleStrip() throws {
        let identifier = UUID().uuidString
        let windows = ["Build A", "Build B", "Detached Shell"].map { title in
            let window = CompactTerminalWindow(contentRect: NSRect(x: 30, y: 30, width: 620, height: 340),
                                               styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.tabbingIdentifier = identifier
            window.tabbingMode = .disallowed
            window.title = title
            let container = TerminalViewContainer { EmptyView() }
            window.contentView = container
            window.install(in: container)
            window.orderBack(nil)
            return window
        }
        defer { for window in windows { window.close() } }
        for window in windows { window.tabbingMode = .preferred }
        let front = windows[0], second = windows[1], single = windows[2]
        front.addTabbedWindow(second, ordered: .above)
        front.activateCompactTab(front, keyboard: false)
        single.makeKeyAndOrderFront(nil)
        let scroll = try #require(descendants(of: single.contentView, type: NSScrollView.self).first)
        #expect(scroll.isHidden)
        let menu = CompactTabInteractions.menu(for: single, in: single)
        let destinations = try #require(menu.item(withTitle: "Move Tab to Window")?.submenu)
        let target = try #require(destinations.item(withTitle: front.title))
        destinations.performActionForItem(at: destinations.index(of: target))
        #expect(single.tabGroup?.selectedWindow === single)
        #expect(single.tabGroup?.windows.count == 3)
        #expect(!scroll.isHidden)
        #expect(descendants(of: single.contentView, type: CompactTabButton.self).count == 3)
    }

    @Test func focusCanLeaveTheStripWithoutConsumingShellTabs() throws {
        let window = CompactTerminalWindow(contentRect: NSRect(x: 40, y: 40, width: 600, height: 300),
                                           styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let container = TerminalViewContainer { EmptyView() }
        let terminal = CompactTestContent()
        window.contentView = container
        container.addSubview(terminal)
        window.install(in: container)
        window.initialFirstResponder = terminal
        window.title = "Build"
        window.makeFirstResponder(terminal)
        let strip = try #require(descendants(of: container, type: CompactTabStrip.self).first)
        let tab = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\t",
            charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
        #expect(!strip.handleFocusKey(tab))
        strip.focusSelectedButton()
        #expect(strip.containsKeyboardFocus)
        #expect(strip.handleFocusKey(tab))
        #expect((window.firstResponder as? NSButton)?.accessibilityLabel() == "New Tab")
        #expect(strip.handleFocusKey(tab))
        #expect(window.firstResponder === terminal)
    }

    @Test func unusedScrollViewportBelongsToTitlebarButControlsRemainClickable() throws {
        let strip = CompactTabStrip()
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 720, height: 24))
        strip.frame = host.bounds
        host.addSubview(strip)
        let windows = [NSWindow(), NSWindow()]
        strip.setWindows(windows, selected: windows[0])
        strip.layoutSubtreeIfNeeded()

        let scroll = try #require(descendants(of: strip, type: NSScrollView.self).first)
        let empty = NSPoint(x: scroll.frame.maxX - 4, y: scroll.frame.midY)
        #expect(host.hitTest(empty) === strip)
        let tab = try #require(descendants(of: strip, type: CompactTabButton.self).first)
        let add = try #require(strip.subviews.compactMap { $0 as? NSButton }.first)
        for control in [tab as NSButton, add] {
            let center = NSPoint(x: control.bounds.midX, y: control.bounds.midY)
            #expect(host.hitTest(control.convert(center, to: host)) === control)
        }
    }

    private func descendants<T: NSView>(of view: NSView?, type: T.Type) -> [T] {
        guard let view else { return [] }
        return ([view as? T].compactMap { $0 }) + view.subviews.flatMap { descendants(of: $0, type: type) }
    }
}

private final class CompactTestContent: NSView {
    override var acceptsFirstResponder: Bool { true }
}
