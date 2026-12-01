import AppKit

/// Actions operate on the window represented by the tab, including background tabs.
@MainActor
enum CompactTabInteractions {
    static func menu(for member: NSWindow, in host: CompactTerminalWindow) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let group = members(of: host)
        guard let tab = member as? CompactTerminalWindow, let index = group.firstIndex(of: tab) else { return menu }
        let count = group.count

        func item(
            _ title: String,
            enabled: Bool = true,
            action: @escaping (CompactTerminalWindow) -> Void
        ) -> NSMenuItem {
            CompactMenuItem(title, enabled: enabled) { [weak tab, weak host] in
                guard let tab, let host, members(of: host).contains(tab),
                      host.attachedSheet == nil, tab.attachedSheet == nil else { return }
                action(tab)
            }
        }

        menu.addItem(item("Rename Tab…") { tab in
            show(tab)
            tab.terminalController?.promptTabTitle()
        })
        let colors = NSMenu(title: "Tab Color")
        colors.autoenablesItems = false
        for color in TerminalTabColor.allCases {
            let selected = tab.tabColor == color
            let choice = item(color.localizedName) { $0.tabColor = color }
            choice.image = color.swatchImage(selected: selected)
            choice.state = selected ? .on : .off
            colors.addItem(choice)
        }
        menu.addItem(withTitle: colors.title, action: nil, keyEquivalent: "").submenu = colors
        menu.addItem(.separator())

        menu.addItem(item("Move Tab Left", enabled: index > 0) { tab in
            guard let current = members(of: tab).firstIndex(of: tab) else { return }
            move(tab, to: tab, at: current - 1)
        })
        menu.addItem(item("Move Tab Right", enabled: index + 1 < count) { tab in
            guard let current = members(of: tab).firstIndex(of: tab) else { return }
            move(tab, to: tab, at: current + 2)
        })
        menu.addItem(item("Move Tab to New Window", enabled: count > 1 && !host.styleMask.contains(.fullScreen)) { tab in
            guard members(of: tab).count > 1, !tab.styleMask.contains(.fullScreen) else { return }
            let frame = (tab.tabGroup?.selectedWindow ?? tab).frame
            detach(tab, topLeft: NSPoint(x: frame.minX + 22, y: frame.maxY - 22), on: tab.screen)
        })

        let targets = NSMenu(title: "Move Tab to Window")
        targets.autoenablesItems = false
        for case let other as CompactTerminalWindow in NSApp.orderedWindows
            where other.isVisible && !other.isMiniaturized && other.attachedSheet == nil {
            let group = members(of: other)
            guard accepts(tab, in: other), !group.contains(tab),
                  (other.tabGroup?.selectedWindow ?? other) === other else { continue }
            targets.addItem(item(other.title) { [weak other] tab in
                guard let other, other.isVisible, !other.isMiniaturized, !members(of: other).contains(tab) else { return }
                move(tab, to: other, at: members(of: other).count)
            })
        }
        let transfer = menu.addItem(withTitle: targets.title, action: nil, keyEquivalent: "")
        transfer.submenu = targets
        transfer.isEnabled = !targets.items.isEmpty
        menu.addItem(.separator())

        menu.addItem(item("Close Tab") { $0.terminalController?.closeTab(nil) })
        menu.addItem(item("Close Other Tabs", enabled: count > 1) { $0.terminalController?.closeOtherTabs(nil) })
        menu.addItem(item("Close Tabs to the Right", enabled: index + 1 < count) {
            $0.terminalController?.closeTabsOnTheRight(nil)
        })
        menu.addItem(.separator())
        menu.addItem(item("Show All Tabs", enabled: count > 1) { $0.toggleTabOverview(nil) })
        return menu
    }

    static func trackDrag(for member: NSWindow, from source: NSView, event: NSEvent) {
        guard event.type == .leftMouseDragged, let tab = member as? CompactTerminalWindow,
              let origin = source.window as? CompactTerminalWindow, members(of: origin).contains(tab),
              origin.attachedSheet == nil, NSApp.isActive else { return }
        let start = screenPoint(for: event)
        let grabOffset = NSPoint(x: start.x - origin.frame.minX, y: origin.frame.maxY - start.y)
        let canDetach = !origin.styleMask.contains(.fullScreen) && origin.tabGroup?.isOverviewVisible != true
        let detachTarget: CompactDetachTarget?
        if canDetach, members(of: origin).count > 1, let content = origin.contentView, content.bounds.height >= 44 {
            detachTarget = CompactDetachTarget(in: content, appearance: source.effectiveAppearance)
        } else {
            detachTarget = nil
        }
        var marked: CompactTerminalWindow?
        var markedIndex: Int?
        var desktopWindows: [Int: Bool] = [:]
        NSCursor.closedHand.push()
        defer {
            marked?.showCompactInsertion(at: nil)
            detachTarget?.removeFromSuperview()
            NSCursor.pop()
        }

        var current = event
        while NSApp.isActive && source.window === origin && members(of: origin).contains(tab) {
            let point = screenPoint(for: current)
            let destination = drop(for: tab, at: point, mayDetach: canDetach, target: detachTarget,
                                   desktopWindows: &desktopWindows)
            if case .newWindow(_, onTarget: true) = destination {
                detachTarget?.highlighted = true
            } else {
                detachTarget?.highlighted = false
            }
            switch destination {
            case let .strip(target, index):
                if marked !== target || markedIndex != index {
                    if marked !== target { marked?.showCompactInsertion(at: nil) }
                    target.showCompactInsertion(at: index)
                    marked = target
                    markedIndex = index
                }
                NSCursor.closedHand.set()
            case .newWindow, .invalid:
                marked?.showCompactInsertion(at: nil)
                marked = nil
                markedIndex = nil
                if case .newWindow = destination {
                    NSCursor.closedHand.set()
                } else {
                    NSCursor.operationNotAllowed.set()
                }
            }

            if current.type == .leftMouseUp {
                switch destination {
                case let .strip(target, index):
                    move(tab, to: target, at: index)
                case let .newWindow(screen, _):
                    detach(tab, topLeft: NSPoint(x: point.x - grabOffset.x, y: point.y + grabOffset.y), on: screen)
                case .invalid:
                    break
                }
                return
            }

            // Pump AppKit events while tracking so application deactivation and sheets can cancel the drag.
            // Only a real left-button release commits. Losing capture or pressing Escape leaves the group intact.
            while true {
                guard NSApp.isActive, source.window === origin, origin.attachedSheet == nil else { return }
                guard let next = NSApp.nextEvent(matching: .any, until: Date(timeIntervalSinceNow: 0.1),
                                                 inMode: .eventTracking, dequeue: true) else {
                    if NSEvent.pressedMouseButtons & 1 == 0 { return }
                    continue
                }
                switch next.type {
                case .leftMouseUp, .leftMouseDragged:
                    current = next
                case .keyDown where next.keyCode == 53, .leftMouseDown, .rightMouseDown:
                    return
                default:
                    NSApp.sendEvent(next)
                    continue
                }
                break
            }
        }
    }

    private enum Drop {
        case strip(CompactTerminalWindow, Int)
        case newWindow(NSScreen, onTarget: Bool)
        case invalid
    }

    private static func screenPoint(for event: NSEvent) -> NSPoint {
        event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
    }

    private static func drop(for tab: CompactTerminalWindow, at point: NSPoint, mayDetach: Bool,
                             target detachTarget: CompactDetachTarget?, desktopWindows: inout [Int: Bool]) -> Drop {
        let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        if let hit = NSApp.window(withWindowNumber: number) {
            if let detachTarget, hit === detachTarget.window, hit.attachedSheet == nil, let screen = hit.screen,
               detachTarget.bounds.contains(detachTarget.convert(hit.convertPoint(fromScreen: point), from: nil)) {
                return .newWindow(screen, onTarget: true)
            }
            guard let target = hit as? CompactTerminalWindow, accepts(tab, in: target),
                  let index = target.compactDropIndex(atScreenPoint: point) else { return .invalid }
            return .strip(target, index)
        }
        guard mayDetach,
              let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(point) }) else { return .invalid }
        if number == 0 { return .newWindow(screen, onTarget: false) }
        // Finder's desktop also has a WindowServer window. Other applications, the Dock and menus reject a drop.
        if desktopWindows[number] == nil {
            guard let windowID = CGWindowID(exactly: number) else { return .invalid }
            let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as? [[String: Any]]
            let level = info?.first?[kCGWindowLayer as String] as? Int
            desktopWindows[number] = level.map { $0 <= Int(CGWindowLevelForKey(.desktopIconWindow)) } ?? false
        }
        return desktopWindows[number] == true ? .newWindow(screen, onTarget: false) : .invalid
    }

    private static func members(of window: NSWindow) -> [NSWindow] {
        window.tabGroup?.windows ?? [window]
    }

    private static func accepts(_ tab: CompactTerminalWindow, in target: CompactTerminalWindow) -> Bool {
        target.tabbingIdentifier == tab.tabbingIdentifier && target.attachedSheet == nil &&
            target.tabGroup?.isOverviewVisible != true && members(of: target).allSatisfy { $0 is CompactTerminalWindow }
    }

    private static func show(_ window: NSWindow) {
        if let group = window.tabGroup, group.windows.contains(window) { group.selectedWindow = window }
        window.makeKeyAndOrderFront(nil)
    }

    private static func detach(_ tab: CompactTerminalWindow, topLeft: NSPoint, on screen: NSScreen?) {
        let originalFrame = (tab.tabGroup?.selectedWindow ?? tab).frame
        let neighbor = members(of: tab).first { $0 !== tab }
        if let group = tab.tabGroup, group.windows.count > 1 { group.removeWindow(tab) }
        show(tab)
        var frame = originalFrame
        frame.origin = NSPoint(x: topLeft.x, y: topLeft.y - frame.height)
        restoreFrame(tab.constrainFrameRect(frame, to: screen), for: tab)
        if let neighbor { restoreFrame(originalFrame, for: neighbor) }
        tab.compactGroupDidChange()
        (neighbor as? CompactTerminalWindow)?.compactGroupDidChange()
    }

    /// AppKit can apply a hidden tab's last frame when it rejoins or becomes visible.
    private static func restoreFrame(_ frame: NSRect, for member: NSWindow) {
        let visible = member.tabGroup?.selectedWindow ?? member
        if !visible.styleMask.contains(.fullScreen), visible.frame != frame {
            visible.setFrame(frame, display: true, animate: false)
        }
    }

    /// The slot is between two tabs in the destination's pre-move order.
    private static func move(_ tab: CompactTerminalWindow, to target: CompactTerminalWindow, at slot: Int) {
        let original = members(of: tab)
        let destination = members(of: target)
        guard let oldIndex = original.firstIndex(of: tab), (0...destination.count).contains(slot),
              tab.attachedSheet == nil, accepts(tab, in: target) else { return }
        let sameGroup = destination.contains(tab)
        let index = sameGroup && slot > oldIndex ? slot - 1 : slot
        if sameGroup && index == oldIndex { return }
        let neighbors = destination.filter { $0 !== tab }
        guard !neighbors.isEmpty else { return }

        let previousSelection = tab.tabGroup?.selectedWindow ?? tab
        let targetSelection = target.tabGroup?.selectedWindow ?? target
        let sourceFrame = previousSelection.frame
        let targetFrame = targetSelection.frame
        defer {
            tab.compactGroupDidChange()
            if !sameGroup, let other = original.first(where: { $0 !== tab }) as? CompactTerminalWindow {
                other.compactGroupDidChange()
            }
            if target !== tab { target.compactGroupDidChange() }
        }
        if original.count > 1 { tab.tabGroup?.removeWindow(tab) }
        if insert(tab, among: neighbors, at: index) {
            let selected = sameGroup ? previousSelection : tab
            show(selected)
            restoreFrame(targetFrame, for: selected)
            if !sameGroup, let neighbor = original.first(where: { $0 !== tab }) {
                restoreFrame(sourceFrame, for: neighbor)
            }
            return
        }

        // AppKit can reject an insertion (e.g. tab overview). Restore the original neighbors and selection.
        if let partial = tab.tabGroup, partial.windows.count > 1 { partial.removeWindow(tab) }
        let previousNeighbors = original.filter { $0 !== tab }
        if previousNeighbors.isEmpty || !insert(tab, among: previousNeighbors, at: oldIndex) {
            restoreFrame(sourceFrame, for: tab)
            tab.orderFront(nil)
        }
        if !sameGroup, let group = targetSelection.tabGroup, group.windows.contains(targetSelection) {
            group.selectedWindow = targetSelection
            restoreFrame(targetFrame, for: targetSelection)
        }
        show(previousSelection)
        restoreFrame(sourceFrame, for: previousSelection)
    }

    private static func insert(_ tab: NSWindow, among neighbors: [NSWindow], at index: Int) -> Bool {
        if index < neighbors.count { return neighbors[index].addTabbedWindowSafely(tab, ordered: .below) }
        return neighbors.last?.addTabbedWindowSafely(tab, ordered: .above) ?? false
    }
}

/// Transient destination inside the source window, also usable when the desktop is covered.
private final class CompactDetachTarget: NSView {
    private let label = NSTextField(labelWithString: "Move Tab to New Window")
    var highlighted = false {
        didSet {
            guard oldValue != highlighted else { return }
            label.textColor = highlighted ? .alternateSelectedControlTextColor : .labelColor
            needsDisplay = true
        }
    }

    init(in container: NSView, appearance: NSAppearance) {
        super.init(frame: .zero)
        self.appearance = appearance
        setAccessibilityIdentifier("compact-tab-detach-target")
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(label.stringValue)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(self, positioned: .above, relativeTo: nil)
        let preferredWidth = widthAnchor.constraint(equalToConstant: ceil(label.intrinsicContentSize.width) + 32)
        preferredWidth.priority = .defaultHigh
        let preferredTop = topAnchor.constraint(equalTo: container.topAnchor, constant: 34)
        preferredTop.priority = .defaultHigh
        let preferredHeight = heightAnchor.constraint(equalToConstant: 32)
        preferredHeight.priority = NSLayoutConstraint.Priority(rawValue: 999)
        NSLayoutConstraint.activate([
            centerXAnchor.constraint(equalTo: container.centerXAnchor),
            preferredTop, preferredHeight,
            topAnchor.constraint(greaterThanOrEqualTo: container.topAnchor, constant: 24),
            bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -2),
            widthAnchor.constraint(lessThanOrEqualTo: container.widthAnchor, constant: -16), preferredWidth,
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        container.layoutSubtreeIfNeeded()
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7)
        (highlighted ? NSColor.selectedContentBackgroundColor : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (highlighted ? NSColor.keyboardFocusIndicatorColor : NSColor.secondaryLabelColor).setStroke()
        path.lineWidth = highlighted ? 2 : 1
        if !highlighted { path.setLineDash([4, 3], count: 2, phase: 0) }
        path.stroke()
    }
}

/// NSMenuItem's target is weak. The item owns its handler for exactly the lifetime of its menu.
private final class CompactMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, enabled: Bool, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: "")
        target = self
        isEnabled = enabled
    }

    required init(coder: NSCoder) { fatalError("Compact menu items are created programmatically") }

    @objc private func invoke() { handler() }
}
