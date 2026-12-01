import AppKit

struct CompactColors: Equatable {
    let bar: NSColor
    let selectedTab: NSColor
    let text: NSColor
    let secondaryText: NSColor
    let edge: NSColor
    let divider: NSColor
    let focus: NSColor

    init(background: NSColor) {
        let black = Self.rgb(0, 0, 0)
        let white = Self.rgb(255, 255, 255)
        let base = background.usingColorSpace(.sRGB) ?? black
        let light = 0.299 * base.redComponent + 0.587 * base.greenComponent + 0.114 * base.blueComponent > 0.5
        func shifted(_ byteOffset: CGFloat) -> NSColor {
            func shift(_ channel: CGFloat) -> CGFloat { min(1, max(0, channel + byteOffset / 255)) }
            return NSColor(srgbRed: shift(base.redComponent), green: shift(base.greenComponent),
                           blue: shift(base.blueComponent), alpha: base.alphaComponent)
        }

        let baseLuminance = Self.luminance(base)
        var selection = shifted(light ? -10 : 11)
        var selectedLuminance = Self.luminance(selection)
        func contrast(_ lhs: CGFloat, _ rhs: CGFloat) -> CGFloat {
            (max(lhs, rhs) + 0.05) / (min(lhs, rhs) + 0.05)
        }
        func score(_ color: NSColor) -> CGFloat {
            let ink = Self.luminance(color)
            return min(contrast(ink, baseLuminance), contrast(ink, selectedLuminance))
        }
        // On a midtone, shifting toward the opposite ink can push the two surfaces
        // across the contrast threshold. Keep both on the same side in that case.
        if max(score(black), score(white)) < 4.5 {
            selection = shifted(contrast(0, baseLuminance) > contrast(1, baseLuminance) ? 11 : -10)
            selectedLuminance = Self.luminance(selection)
        }
        let darkInk = score(black) > score(white)
        let fallback = darkInk ? black : white
        let primary = darkInk ? Self.rgb(35, 42, 42) : Self.rgb(218, 225, 233)
        let secondary = darkInk ? Self.rgb(83, 91, 96) : Self.rgb(163, 170, 179)
        let ring = darkInk ? Self.rgb(32, 86, 162) : Self.rgb(142, 188, 255)
        let active = score(primary) >= 4.5 ? primary : fallback
        func mixed(_ fraction: CGFloat) -> NSColor {
            func mix(_ value: CGFloat, _ ink: CGFloat) -> CGFloat { value + (ink - value) * fraction }
            return NSColor(srgbRed: mix(base.redComponent, active.redComponent),
                           green: mix(base.greenComponent, active.greenComponent),
                           blue: mix(base.blueComponent, active.blueComponent), alpha: 1)
        }
        bar = background
        selectedTab = selection
        text = active
        secondaryText = score(secondary) >= 4.5 ? secondary : active
        focus = score(ring) >= 3 ? ring : fallback
        edge = mixed(0.18)
        divider = mixed(0.25)
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }

    private static func luminance(_ rgb: NSColor) -> CGFloat {
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }
}

@MainActor
enum CompactTitlePresentation {
    static func font(_ configuredFont: NSFont?, weight: NSFont.Weight) -> NSFont {
        let size: CGFloat = 12
        guard let configuredFont else { return .systemFont(ofSize: size, weight: weight) }
        let sized = NSFontManager.shared.convert(configuredFont, toSize: size)
        guard weight != .regular, let family = sized.familyName else { return sized }
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: family, .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue],
        ])
        guard let weighted = NSFont(descriptor: descriptor, size: size), weighted.familyName == family else { return sized }
        return weighted
    }

    /// Keep the distinguishing end of a long path. AppKit handles ordinary text truncation.
    static func displayTitle(_ title: String, fitting width: CGFloat, font: NSFont) -> String {
        guard width >= 24, title.contains("/") else { return title }
        func fits(_ value: String) -> Bool { (value as NSString).size(withAttributes: [.font: font]).width <= width }
        guard !fits(title) else { return title }
        var components = title.components(separatedBy: "/")
        let trailingSlash = components.last == ""
        if trailingSlash { components.removeLast() }
        guard var leaf = components.popLast(), !leaf.isEmpty, let root = components.first else { return title }
        if trailingSlash { leaf += "/" }

        var prefix = root + "/…/"
        guard fits(prefix + leaf) else {
            prefix = root.isEmpty || root == "~" ? root + "/…" : "…"
            let characters = Array(leaf)
            var lower = 0
            var upper = characters.count
            while lower < upper {
                let middle = lower + (upper - lower) / 2
                if fits(prefix + String(characters[middle...])) { upper = middle } else { lower = middle + 1 }
            }
            return prefix + String(characters[lower...])
        }
        var best = prefix + leaf
        prefix = root
        for part in components.dropFirst() {
            prefix += "/" + part
            let candidate = prefix + "/…/" + leaf
            guard fits(candidate) else { break }
            best = candidate
        }
        return best
    }

    static func configure(_ label: NSTextField, title: String, font configuredFont: NSFont?, color: NSColor, width: CGFloat) {
        let resolved = font(configuredFont, weight: .medium)
        let displayed = displayTitle(title, fitting: width, font: resolved)
        if label.font != resolved { label.font = resolved }
        if label.textColor != color { label.textColor = color }
        if label.stringValue != displayed { label.stringValue = displayed }
        if label.toolTip != title { label.toolTip = title }
        if label.accessibilityLabel() != title { label.setAccessibilityLabel(title) }
        if label.lineBreakMode != .byTruncatingTail { label.lineBreakMode = .byTruncatingTail }
    }
}

final class CompactTabButton: NSButton {
    weak var sessionWindow: NSWindow?
    var onActivate: ((_ keyboard: Bool) -> Void)?
    var onNavigate: ((_ keyCode: UInt16) -> Bool)?
    var onDrag: ((_ event: NSEvent) -> Void)?
    var onMenu: ((_ event: NSEvent?) -> NSMenu?)?

    private struct Presentation: Equatable {
        let title: String
        let font: NSFont?
        let selected: Bool
        let colors: CompactColors
        let mark: NSColor?
    }

    private var presentation: Presentation?
    private var hoverTracking: NSTrackingArea?
    private var hovered = false
    private var pressEvent: NSEvent?
    private var measuredWidth: CGFloat = -1
    private var displayed = ""
    private var textWidth: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setButtonType(.radio)
        isBordered = false
        focusRingType = .none // The inset ring fits within the 24 pt strip.
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilitySubrole(.tabButtonSubrole)
        target = self
        action = #selector(activateFromControl)
    }

    required init?(coder: NSCoder) { nil }

    func configure(title: String, font: NSFont?, selected: Bool, colors: CompactColors, mark: NSColor?) {
        let next = Presentation(title: title, font: font, selected: selected, colors: colors, mark: mark)
        guard presentation != next else { return }
        let old = presentation
        presentation = next
        if old?.title != title {
            self.title = title
            toolTip = title
            setAccessibilityLabel(title)
        }
        if old?.selected != selected {
            state = selected ? .on : .off
            setAccessibilitySelected(selected)
        }
        if old == nil || old?.font != font || old?.selected != selected {
            self.font = CompactTitlePresentation.font(font, weight: selected ? .semibold : .regular)
        }
        if old?.title != title || old?.font != font || old?.selected != selected || (old?.mark == nil) != (mark == nil) {
            measuredWidth = -1
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let p = presentation, let font else { return }
        let scale = window?.backingScaleFactor ?? 1
        if p.selected {
            p.colors.selectedTab.setFill()
            bounds.intersection(dirtyRect).fill()
            p.colors.edge.setFill()
            NSRect(x: bounds.minX, y: isFlipped ? bounds.maxY - 1 / scale : bounds.minY,
                   width: bounds.width, height: 1 / scale).fill()
        }
        let markSpace: CGFloat = p.mark == nil ? 0 : 12
        let available = max(0, bounds.width - 24 - markSpace)
        if measuredWidth != available {
            displayed = CompactTitlePresentation.displayTitle(p.title, fitting: available, font: font)
            textWidth = min(available, ceil((displayed as NSString).size(withAttributes: [.font: font]).width))
            measuredWidth = available
        }
        let start = bounds.midX - (textWidth + markSpace) / 2
        if let mark = p.mark {
            mark.setFill()
            NSBezierPath(ovalIn: NSRect(x: start, y: bounds.midY - 2.5, width: 5, height: 5)).fill()
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = .center
        let height = ceil(font.ascender - font.descender + font.leading)
        let textRect = NSRect(x: start + markSpace, y: ((bounds.midY - height / 2) * scale).rounded() / scale,
                              width: textWidth, height: height)
        (displayed as NSString).draw(in: textRect, withAttributes: [
            .font: font, .foregroundColor: p.selected || hovered ? p.colors.text : p.colors.secondaryText,
            .paragraphStyle: paragraph,
        ])
        p.colors.divider.setFill()
        NSRect(x: bounds.maxX - 1 / scale, y: bounds.midY - 6, width: 1 / scale, height: 12).fill()
        if p.selected && NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            p.colors.text.setFill()
            let line = NSRect(x: bounds.midX - 12, y: isFlipped ? bounds.maxY - 3 : bounds.minY + 1, width: 24, height: 2)
            NSBezierPath(roundedRect: line, xRadius: 1, yRadius: 1).fill()
        }
        if window?.firstResponder === self && window?.isKeyWindow == true {
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
            p.colors.focus.setStroke()
            ring.lineWidth = 2
            ring.stroke()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTracking { removeTrackingArea(hoverTracking) }
        let tracking = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
                                      owner: self, userInfo: nil)
        addTrackingArea(tracking)
        hoverTracking = tracking
    }

    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }

    private func setHover(_ value: Bool) {
        guard hovered != value else { return }
        hovered = value
        if presentation?.selected == false { needsDisplay = true }
    }

    override var acceptsFirstResponder: Bool {
        // A click should never ask AppKit to resign the terminal's insertion point.
        let current = NSApp?.currentEvent?.type
        return isEnabled && current != .leftMouseDown && current != .rightMouseDown
    }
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

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        if event.modifierFlags.contains(.control) {
            pressEvent = nil
            rightMouseDown(with: event)
        } else {
            pressEvent = event
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressEvent?.locationInWindow else { return }
        let point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) >= 4 else { return }
        pressEvent = nil // The strip owns the remaining drag, including cancellation.
        onDrag?(event)
    }

    override func mouseUp(with event: NSEvent) {
        guard let down = pressEvent else { return }
        pressEvent = nil
        guard isEnabled else { return }
        // AppKit can deliver a multi-click sequence to its original button
        // even when the second press and release both land on its neighbour.
        if down.clickCount == 2, !bounds.contains(convert(down.locationInWindow, from: nil)) {
            if let tab = tabAtMouseLocation(down), tab !== self, tab.isEnabled, tabAtMouseLocation(event) === tab {
                tab.onActivate?(false)
            }
            return
        }
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        // A second click can cross a tab boundary. Only the visible member
        // owns a titlebar double-click; clicking another member selects it.
        if down.clickCount == 2, let window, sessionWindow === (window.tabGroup?.selectedWindow ?? window) {
            window.performCompactTitlebarDoubleClick(down: down, up: event)
        } else {
            onActivate?(false)
        }
    }

    private func tabAtMouseLocation(_ event: NSEvent) -> CompactTabButton? {
        guard let content = window?.contentView, let frame = content.superview else { return nil }
        return content.hitTest(frame.convert(event.locationInWindow, from: nil)) as? CompactTabButton
    }

    override func menu(for event: NSEvent) -> NSMenu? { onMenu?(event) ?? super.menu(for: event) }

    override func rightMouseDown(with event: NSEvent) {
        guard isEnabled, let menu = menu(for: event) else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    private func openKeyboardMenu() -> Bool {
        guard isEnabled, let menu = onMenu?(nil) else { return false }
        menu.popUp(positioning: nil, at: NSPoint(x: bounds.minX + 9, y: isFlipped ? bounds.maxY : bounds.minY), in: self)
        return true
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.shift, .control, .option, .command])
        if event.keyCode == 109, modifiers == .shift, openKeyboardMenu() { return }
        if modifiers.isEmpty {
            switch event.keyCode {
            case 36, 49, 76:
                performClick(nil)
                return
            case 115, 119, 123, 124:
                if onNavigate?(event.keyCode) == true { return }
            default: break
            }
        }
        super.keyDown(with: event)
    }

    @objc private func activateFromControl() { performClick(nil) }
    override func performClick(_ sender: Any?) { if isEnabled { onActivate?(true) } }
    override func accessibilityValue() -> Any? { NSNumber(value: state == .on) }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, let onActivate else { return false }
        onActivate(true)
        return true
    }
    override func accessibilityPerformShowMenu() -> Bool { openKeyboardMenu() }
}
