import AppKit

/// AppKit owns the group and its selected window. Each member observes only its
/// own title and sends changes directly to the group's currently displayed strip.
final class CompactTerminalWindow: TerminalWindow {
    private let strip = CompactTabStrip()
    private weak var observedGroup: NSWindowTabGroup?
    private var membership: NSKeyValueObservation?
    private var selection: NSKeyValueObservation?
    private var ownTitle: NSKeyValueObservation?
    private var refreshPending = false
    private var closing = false

    override var supportsUpdateAccessory: Bool { false }

    override func awakeFromNib() {
        super.awakeFromNib()
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        tabbingIdentifier = "GhosttyCompact"
    }

    func install(in container: TerminalViewContainer) {
        container.installTitlebar(strip, height: CompactTabStrip.height)
        if ownTitle == nil {
            ownTitle = observe(\.title, options: [.new]) { member, _ in
                member.visibleCompactWindow?.refreshCompactTab(member)
            }
        }
        installFocusCommand()
        syncGroup()
    }

    private func installFocusCommand() {
        guard let menu = NSApp.windowsMenu else { return }
        let action = #selector(focusCompactTabBar(_:))
        guard !menu.items.contains(where: { $0.action == action }) else { return }
        let item = NSMenuItem(title: String(localized: "Focus Tab Bar"), action: action, keyEquivalent: "")
        let index = menu.items.firstIndex { $0.action == #selector(NSApplication.arrangeInFront(_:)) }
        menu.insertItem(item, at: index ?? 0)
    }

    @objc private func focusCompactTabBar(_ sender: Any?) { strip.focusSelectedButton() }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, strip.handleFocusKey(event) { return }
        super.sendEvent(event)
    }

    override func addTitlebarAccessoryViewController(_ child: NSTitlebarAccessoryViewController) {
        let native = isTabBar(child)
        super.addTitlebarAccessoryViewController(child)
        if native {
            child.isHidden = true
            child.view.isHidden = true
            child.view.setAccessibilityElement(false)
            child.view.setAccessibilityChildren([])
        }
    }

    override func becomeKey() {
        super.becomeKey()
        syncGroup()
        // AppKit may publish its new selectedWindow after becomeKey returns.
        scheduleGroupSync()
    }

    private var visibleCompactWindow: CompactTerminalWindow? {
        if let selected = tabGroup?.selectedWindow { return selected as? CompactTerminalWindow }
        return self
    }

    private func scheduleGroupSync() {
        guard !refreshPending, !closing, strip.superview != nil else { return }
        refreshPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshPending = false
            self.syncGroup()
        }
    }

    private func syncGroup() {
        guard !closing, strip.superview != nil else { return }
        let group = tabGroup
        if observedGroup !== group {
            membership = group?.observe(\.windows, options: [.new]) { [weak self] group, _ in
                guard let self, group.selectedWindow === self else { return }
                self.scheduleGroupSync()
            }
            selection = group?.observe(\.selectedWindow, options: [.new]) { [weak self] group, _ in
                guard let self, group.selectedWindow === self else { return }
                self.scheduleGroupSync()
            }
            observedGroup = group
        }
        guard visibleCompactWindow === self else { return }
        let members = group?.windows ?? []
        strip.setWindows(members.isEmpty ? [self] : members, selected: self)
    }

    /// Moving an already-key window to a different group need not send becomeKey.
    /// Rebind the member and refresh each affected group's visible strip immediately.
    func compactGroupDidChange() {
        syncGroup()
        scheduleGroupSync()
        if let visible = visibleCompactWindow, visible !== self {
            visible.syncGroup()
            visible.scheduleGroupSync()
        }
    }

    func refreshCompactTab(_ member: NSWindow) { strip.refresh(member) }

    override var tabColor: TerminalTabColor {
        didSet { visibleCompactWindow?.refreshCompactTab(self) }
    }

    override var titlebarFont: NSFont? {
        didSet { strip.titleFont = titlebarFont }
    }

    func activateCompactTab(_ member: NSWindow, keyboard: Bool) {
        guard member === self || tabGroup?.windows.contains(member) == true else { return }
        if let group = member.tabGroup, group.selectedWindow !== member { group.selectedWindow = member }
        if !member.isKeyWindow { member.makeKeyAndOrderFront(nil) }
        guard let target = member as? CompactTerminalWindow else { return }
        target.syncGroup()
        if keyboard {
            target.strip.focusSelectedButton()
        } else if target.strip.containsKeyboardFocus {
            target.strip.returnFocusToTerminal()
        }
    }

    func compactDropIndex(atScreenPoint point: NSPoint) -> Int? {
        guard !closing, visibleCompactWindow === self else { return nil }
        return strip.dropIndex(at: strip.convert(convertPoint(fromScreen: point), from: nil))
    }

    func showCompactInsertion(at index: Int?) { strip.showInsertion(at: index) }

    override func syncAppearance(_ surfaceConfig: Ghostty.SurfaceView.DerivedConfig) {
        super.syncAppearance(surfaceConfig)
        let color = preferredBackgroundColor ?? derivedConfig.backgroundColor
        strip.appearance = NSAppearance(named: color.isLightColor ? .aqua : .darkAqua)
        strip.colors = CompactColors(background: color)
    }

    override func close() {
        closing = true
        ownTitle = nil
        membership = nil
        selection = nil
        super.close()
    }
}

// A Compact strip is inside full-size window content. Hand the completed
// double-click to AppKit's window frame, which applies the user's titlebar
// action (including native tiling, margins and restore geometry).
extension NSWindow {
    func performCompactTitlebarDoubleClick(down: NSEvent, up: NSEvent) {
        guard let frameView = contentView?.superview,
              down.window === self, up.window === self else { return }
        frameView.mouseDown(with: down)
        frameView.mouseUp(with: up)
    }
}

/// A single window's centered title also accepts a context click and a drag to
/// another Compact bar. The surrounding unoccupied strip still moves the window.
private final class CompactCenteredTitle: NSTextField {
    var makeMenu: (() -> NSMenu?)?
    var beginDrag: ((NSEvent) -> Void)?

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { needsDisplay = true }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { needsDisplay = true }
        return resigned
    }

    private var textTarget: NSRect {
        let width = min(bounds.width, ceil(attributedStringValue.size().width) + 12)
        return NSRect(x: (bounds.width - width) / 2, y: 0, width: width, height: bounds.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let parent = superview, textTarget.contains(convert(point, from: parent)) else { return nil }
        return self
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if window?.firstResponder === self {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            let outline = NSBezierPath(roundedRect: textTarget.insetBy(dx: 1, dy: 0.5), xRadius: 3, yRadius: 3)
            outline.lineWidth = 1
            outline.stroke()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() }

    @discardableResult
    func openKeyboardMenu() -> Bool {
        guard let menu = makeMenu?() else { return false }
        menu.popUp(positioning: nil, at: NSPoint(x: textTarget.minX, y: bounds.minY), in: self)
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool { openKeyboardMenu() }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), let menu = makeMenu?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            return
        }
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp {
                if event.clickCount == 2, textTarget.contains(convert(next.locationInWindow, from: nil)) {
                    window?.performCompactTitlebarDoubleClick(down: event, up: next)
                }
                return
            }
            let start = event.locationInWindow, current = next.locationInWindow
            if hypot(current.x - start.x, current.y - start.y) >= 4 {
                beginDrag?(next)
                return
            }
        }
    }
}

private final class CompactAddTabButton: NSButton {
    override var acceptsFirstResponder: Bool { true }
}

private final class CompactStripOverlay: NSView {
    var leadingFade = false
    var trailingFade = false
    var viewport = NSRect.zero
    var insertionX: CGFloat?
    var barColor = NSColor.black
    var focusColor = NSColor.controlAccentColor

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard !viewport.isEmpty else { return }
        let shade = barColor.withAlphaComponent(0.85)
        let clear = barColor.withAlphaComponent(0)
        let fade = NSGradient(starting: shade, ending: clear)
        if leadingFade {
            fade?.draw(in: NSRect(x: viewport.minX, y: 0, width: 12, height: bounds.height), angle: 0)
        }
        if trailingFade {
            fade?.draw(in: NSRect(x: viewport.maxX - 12, y: 0, width: 12, height: bounds.height), angle: 180)
        }
        if let x = insertionX {
            focusColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: x - 1, y: 3, width: 2, height: bounds.height - 6),
                         xRadius: 1, yRadius: 1).fill()
        }
    }
}

final class CompactTabStrip: NSView {
    static let height: CGFloat = 24
    private static let tabWidth: CGFloat = 175
    private static let trafficLightInset: CGFloat = 76
    private let label = CompactCenteredTitle(labelWithString: "")
    private let scroll = NSScrollView()
    private let list = NSView()
    private let add = CompactAddTabButton()
    private let overlay = CompactStripOverlay()
    private var buttons: [ObjectIdentifier: CompactTabButton] = [:]
    private var order: [ObjectIdentifier] = []
    private weak var selected: NSWindow?
    private var insertion: Int?
    private var revealSelection = false
    private var priorWidth: CGFloat = -1
    private weak var previousContentResponder: NSView?
    var titleFont: NSFont? {
        didSet { if titleFont != oldValue { updateAppearance() } }
    }
    var colors = CompactColors(background: .black) {
        didSet { if colors != oldValue { updateAppearance() } }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        label.alignment = .center
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsetsZero
        scroll.borderType = .noBorder
        scroll.documentView = list
        list.setAccessibilityElement(true)
        list.setAccessibilityRole(.tabGroup)
        list.setAccessibilityLabel(String(localized: "Tabs"))
        add.title = "+"
        add.toolTip = String(localized: "New Tab")
        add.setAccessibilityLabel(add.toolTip)
        add.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
        add.imagePosition = .imageOnly
        add.isBordered = false
        add.target = self
        add.action = #selector(newTab)
        overlay.setAccessibilityElement(false)
        label.makeMenu = { [weak self] in
            guard let host = self?.window as? CompactTerminalWindow else { return nil }
            return CompactTabInteractions.menu(for: host, in: host)
        }
        label.beginDrag = { [weak self] event in
            guard let self, let host = self.window as? CompactTerminalWindow else { return }
            CompactTabInteractions.trackDrag(for: host, from: self.label, event: event)
        }
        for view in [label, scroll, add, overlay] { addSubview(view) }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(updateOverlay),
            name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        updateAppearance()
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let damaged = bounds.intersection(dirtyRect)
        colors.bar.setFill()
        damaged.fill()
        colors.edge.setFill()
        let pixel = 1 / (window?.backingScaleFactor ?? 1)
        NSRect(x: 0, y: bounds.minY, width: bounds.width, height: pixel).intersection(damaged).fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit === list || hit === scroll.contentView || hit === scroll { return self }
        return hit
    }

    override func mouseDown(with event: NSEvent) {
        guard event.clickCount == 2, !event.modifierFlags.contains(.control) else {
            window?.performDrag(with: event)
            return
        }
        let start = event.locationInWindow
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp {
                window?.performCompactTitlebarDoubleClick(down: event, up: next)
                return
            }
            let point = next.locationInWindow
            if hypot(point.x - start.x, point.y - start.y) >= 4 {
                window?.performDrag(with: event)
                return
            }
        }
    }

    @objc private func newTab() { (window as? TerminalWindow)?.terminalController?.newTab(self) }

    func setWindows(_ windows: [NSWindow], selected: NSWindow) {
        let ids = windows.map(ObjectIdentifier.init)
        let changedOrder = order != ids
        let priorFocus = window?.firstResponder as? CompactTabButton
        let wasFocusingTitle = window?.firstResponder === label
        let changedSelection = self.selected !== selected
        self.selected = selected
        if changedOrder {
            let current = Set(ids)
            for id in order where !current.contains(id) {
                buttons.removeValue(forKey: id)?.removeFromSuperview()
            }
            for (index, member) in windows.enumerated() {
                let id = ObjectIdentifier(member)
                let button = buttons[id] ?? makeButton(for: member)
                buttons[id] = button
                button.frame = NSRect(x: CGFloat(index) * Self.tabWidth, y: 0,
                                      width: Self.tabWidth, height: Self.height)
            }
            order = ids
            list.setFrameSize(NSSize(width: CGFloat(order.count) * Self.tabWidth, height: Self.height))
            let tabs = order.compactMap { buttons[$0] }
            list.setAccessibilityChildren(tabs)
            list.setAccessibilityTabs(tabs)
        }
        let multi = windows.count > 1
        scroll.isHidden = !multi
        label.isHidden = multi
        if multi {
            for member in windows { refresh(member) }
        } else {
            refreshCenteredTitle()
        }
        if let active = buttons[ObjectIdentifier(selected)], changedSelection || changedOrder {
            list.setAccessibilitySelectedChildren([active])
            NSAccessibility.post(element: list, notification: .selectedChildrenChanged)
        }
        if changedOrder, priorFocus != nil || wasFocusingTitle {
            if multi {
                if priorFocus?.sessionWindow !== selected || wasFocusingTitle { focusSelectedButton() }
            } else {
                returnFocusToTerminal()
            }
        }
        if changedOrder || changedSelection {
            revealSelection = true
            needsLayout = true
        }
    }

    private func makeButton(for member: NSWindow) -> CompactTabButton {
        let button = CompactTabButton()
        button.sessionWindow = member
        button.onActivate = { [weak self, weak member] keyboard in
            guard let member else { return }
            (self?.window as? CompactTerminalWindow)?.activateCompactTab(member, keyboard: keyboard)
        }
        button.onNavigate = { [weak self, weak member] key in
            guard let self, let member else { return false }
            return self.navigate(from: member, key: key)
        }
        button.onDrag = { [weak button, weak member] event in
            guard let button, let member else { return }
            CompactTabInteractions.trackDrag(for: member, from: button, event: event)
        }
        button.onMenu = { [weak self, weak member] _ in
            guard let member, let host = self?.window as? CompactTerminalWindow else { return nil }
            return CompactTabInteractions.menu(for: member, in: host)
        }
        list.addSubview(button)
        return button
    }

    func refresh(_ member: NSWindow) {
        if label.isHidden {
            guard let button = buttons[ObjectIdentifier(member)] else { return }
            button.configure(title: member.title, font: titleFont, selected: member === selected, colors: colors,
                             mark: (member as? TerminalWindow)?.tabColor.displayColor)
            return
        }
        if member === selected { refreshCenteredTitle() }
    }

    private func updateAppearance() {
        add.contentTintColor = colors.secondaryText
        overlay.barColor = colors.bar
        overlay.focusColor = colors.focus
        if label.isHidden {
            for button in buttons.values {
                if let member = button.sessionWindow { refresh(member) }
            }
        } else {
            refreshCenteredTitle()
        }
        overlay.needsDisplay = true
        needsDisplay = true
    }

    private func refreshCenteredTitle() {
        CompactTitlePresentation.configure(label, title: selected?.title ?? "", font: titleFont,
                                           color: colors.text, width: max(0, label.bounds.width - 4))
    }

    private func navigate(from member: NSWindow, key: UInt16) -> Bool {
        guard let index = order.firstIndex(of: ObjectIdentifier(member)), order.count > 1 else { return false }
        let next: Int
        switch key {
        case 123: next = (index + order.count - 1) % order.count
        case 124: next = (index + 1) % order.count
        case 115: next = 0
        case 119: next = order.count - 1
        default: return false
        }
        guard let target = buttons[order[next]]?.sessionWindow else { return false }
        (window as? CompactTerminalWindow)?.activateCompactTab(target, keyboard: true)
        return true
    }

    var containsKeyboardFocus: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: self)
    }

    func focusSelectedButton() {
        guard let window, let selected else { return }
        if !containsKeyboardFocus, let view = window.firstResponder as? NSView {
            previousContentResponder = view
        }
        if !scroll.isHidden, let button = buttons[ObjectIdentifier(selected)] {
            button.scrollToVisible(button.bounds)
            window.makeFirstResponder(button)
        } else {
            window.makeFirstResponder(label)
        }
        updateOverlay()
    }

    func returnFocusToTerminal() {
        guard let window else { return }
        let surface = (window as? TerminalWindow)?.terminalController?.focusedSurface
        let fallback = previousContentResponder?.window === window ? previousContentResponder : nil
        window.makeFirstResponder(surface ?? fallback ?? window.initialFirstResponder)
        updateOverlay()
    }

    /// The terminal owns Tab for shell completion. Only handle these keys after
    /// focus has explicitly entered the strip, e.g. via Window > Focus Tab Bar.
    func handleFocusKey(_ event: NSEvent) -> Bool {
        guard containsKeyboardFocus, let window else { return false }
        let modifiers = event.modifierFlags.intersection([.shift, .command, .control, .option])
        if event.keyCode == 53, modifiers.isEmpty {
            returnFocusToTerminal()
            return true
        }
        if event.keyCode == 109, modifiers == .shift, window.firstResponder === label {
            return label.openKeyboardMenu()
        }
        guard event.keyCode == 48, modifiers.isEmpty || modifiers == .shift else { return false }
        let atAdd = window.firstResponder === add
        if atAdd && modifiers == .shift {
            focusSelectedButton()
        } else if !atAdd && modifiers.isEmpty {
            window.makeFirstResponder(add)
            updateOverlay()
        } else {
            returnFocusToTerminal()
        }
        return true
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        add.frame = NSRect(x: max(0, width - 28), y: 0, width: 24, height: Self.height)
        let left = Self.trafficLightInset
        scroll.frame = NSRect(x: left, y: 0, width: max(0, add.frame.minX - 18 - left), height: Self.height)
        let titleWidth = max(0, width - 2 * left)
        let labelHeight = ceil(label.intrinsicContentSize.height)
        label.frame = NSRect(x: left, y: floor((Self.height - labelHeight) / 2),
                             width: titleWidth, height: labelHeight)
        if !label.isHidden, priorWidth != width { refreshCenteredTitle() }
        overlay.frame = bounds
        if revealSelection || priorWidth != width, !scroll.isHidden,
           let selected, let button = buttons[ObjectIdentifier(selected)] {
            list.scrollToVisible(button.frame)
        }
        priorWidth = width
        revealSelection = false
        updateOverlay()
    }

    func dropIndex(at point: NSPoint) -> Int? {
        let viewport = scroll.frame
        guard viewport.width > 0, bounds.contains(point), point.x >= viewport.minX,
              point.x <= viewport.maxX else { return nil }
        if scroll.isHidden { return point.x < viewport.midX ? 0 : order.count }
        let clip = scroll.contentView
        if abs(point.x - viewport.minX) < 16 || abs(point.x - viewport.maxX) < 16 {
            let step: CGFloat = point.x < viewport.midX ? -16 : 16
            let limit = max(0, list.bounds.width - clip.bounds.width)
            clip.scroll(to: NSPoint(x: min(limit, max(0, clip.bounds.minX + step)), y: 0))
            scroll.reflectScrolledClipView(clip)
        }
        let x = list.convert(point, from: self).x
        return max(0, min(order.count, Int(floor(x / Self.tabWidth + 0.5))))
    }

    func showInsertion(at index: Int?) {
        insertion = index
        updateOverlay()
    }

    @objc private func updateOverlay() {
        let viewport = scroll.frame.intersection(bounds)
        overlay.viewport = viewport
        let visible = scroll.contentView.bounds
        let drawFades = !scroll.isHidden && !containsKeyboardFocus
        overlay.leadingFade = drawFades && visible.minX > 0.5
        overlay.trailingFade = drawFades && visible.maxX + 0.5 < list.bounds.width
        overlay.insertionX = insertion.map { index in
            let x = scroll.isHidden ? (index == 0 ? viewport.minX : viewport.maxX)
                : convert(NSPoint(x: CGFloat(index) * Self.tabWidth, y: 0), from: list).x
            return min(viewport.maxX - 1, max(viewport.minX + 1, x))
        }
        overlay.needsDisplay = true
    }
}
