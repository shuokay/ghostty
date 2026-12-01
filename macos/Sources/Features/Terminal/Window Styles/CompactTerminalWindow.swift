import AppKit

/// Keep AppKit's window group and Ghostty's session controllers as the source of truth.
final class CompactTerminalWindow: TerminalWindow {
    private let strip = CompactTabStrip()
    private weak var observedGroup: NSWindowTabGroup?
    private var membership: NSKeyValueObservation?
    private var titles: [NSKeyValueObservation] = []

    override var supportsUpdateAccessory: Bool { false }

    override func awakeFromNib() {
        super.awakeFromNib()
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        // AppKit should only merge windows with matching chrome.
        tabbingIdentifier = "GhosttyCompact"
    }

    func install(in container: TerminalViewContainer) {
        container.installTitlebar(strip, height: 24)
        refreshMembership()
    }

    override func addTitlebarAccessoryViewController(_ child: NSTitlebarAccessoryViewController) {
        let nativeStrip = isTabBar(child)
        super.addTitlebarAccessoryViewController(child)
        if nativeStrip {
            child.isHidden = true
            child.view.isHidden = true
            child.view.setAccessibilityElement(false)
            child.view.setAccessibilityChildren([])
        }
    }

    override func becomeKey() {
        super.becomeKey()
        refreshMembership()
    }

    private func refreshMembership() {
        guard strip.superview != nil else { return }
        if observedGroup !== tabGroup {
            observedGroup = tabGroup
            membership = tabGroup?.observe(\.windows, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.refreshMembership() }
            }
        }
        let members = tabGroup?.windows ?? [self]
        strip.setWindows(members.isEmpty ? [self] : members, selected: self)
        titles = members.map { member in
            member.observe(\.title, options: [.new]) { [weak self] _, _ in
                self?.strip.refreshTitles()
            }
        }
    }

    override func syncAppearance(_ surfaceConfig: Ghostty.SurfaceView.DerivedConfig) {
        super.syncAppearance(surfaceConfig)
        let color = preferredBackgroundColor ?? derivedConfig.backgroundColor
        strip.appearance = NSAppearance(named: color.isLightColor ? .aqua : .darkAqua)
        strip.colors = color.isLightColor ? .light : .dark
    }

    override func close() {
        membership = nil
        titles.removeAll()
        super.close()
    }
}

private struct CompactColors: Equatable {
    let bar: NSColor
    let selectedTab: NSColor
    let text: NSColor
    let edge: NSColor

    private init(_ bar: Int, _ selectedTab: Int, _ text: Int, _ edge: Int) {
        func rgb(_ value: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(value >> 16) / 255,
                    green: CGFloat((value >> 8) & 255) / 255,
                    blue: CGFloat(value & 255) / 255, alpha: 1)
        }
        self.bar = rgb(bar)
        self.selectedTab = rgb(selectedTab)
        self.text = rgb(text)
        self.edge = rgb(edge)
    }

    static let dark = Self(0x22262c, 0x2d3137, 0xdae1e9, 0x43474e)
    static let light = Self(0xe9ece8, 0xdfe2de, 0x232a2a, 0xccd1cb)
}

private final class CompactTabButton: NSButton {
    weak var sessionWindow: NSWindow?
    var colors = CompactColors.dark

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        bounds.clip()
        if state == .on {
            colors.selectedTab.setFill()
            bounds.fill()
        }
        super.draw(dirtyRect)
        colors.edge.setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill()
    }
}

private final class CompactTabStrip: NSView {
    var colors = CompactColors.dark {
        didSet {
            guard colors != oldValue else { return }
            needsDisplay = true
            refreshTitles()
        }
    }

    private let label = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let stack = NSStackView()
    private let add = NSButton()
    private var buttons: [CompactTabButton] = []
    private weak var selected: NSWindow?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsetsZero
        scroll.borderType = .noBorder
        stack.orientation = .horizontal
        stack.spacing = 0
        scroll.documentView = stack
        add.title = "+"
        add.setAccessibilityLabel("New Tab")
        add.toolTip = "New Tab"
        add.isBordered = false
        add.target = self
        add.action = #selector(newTab)
        for view in [label, scroll, add] {
            addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 76),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 76),
            scroll.trailingAnchor.constraint(equalTo: add.leadingAnchor, constant: -18),
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            add.widthAnchor.constraint(equalToConstant: 24), add.heightAnchor.constraint(equalToConstant: 24),
            add.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4), add.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        colors.bar.setFill()
        // AppKit can invalidate beyond this view when drawing a full-size content window.
        bounds.intersection(dirtyRect).fill()
        colors.edge.setFill()
        NSRect(x: 0, y: isFlipped ? bounds.maxY - 1 : bounds.minY,
               width: bounds.width, height: 1).intersection(dirtyRect).fill()
    }

    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }

    @objc private func newTab() { (window as? TerminalWindow)?.terminalController?.newTab(self) }

    @objc private func activate(_ sender: CompactTabButton) {
        sender.sessionWindow?.makeKeyAndOrderFront(nil)
    }

    func setWindows(_ windows: [NSWindow], selected: NSWindow) {
        self.selected = selected
        if buttons.map({ $0.sessionWindow }) != windows.map(Optional.some) {
            for button in buttons { stack.removeArrangedSubview(button); button.removeFromSuperview() }
            buttons = windows.map { member in
                let button = CompactTabButton()
                button.sessionWindow = member
                button.isBordered = false
                button.setButtonType(.toggle)
                (button.cell as? NSButtonCell)?.showsStateBy = []
                button.lineBreakMode = .byTruncatingTail
                button.target = self
                button.action = #selector(activate(_:))
                stack.addArrangedSubview(button)
                button.widthAnchor.constraint(equalToConstant: 175).isActive = true
                button.heightAnchor.constraint(equalToConstant: 24).isActive = true
                return button
            }
            stack.setFrameSize(NSSize(width: 175 * windows.count, height: 24))
        }
        scroll.isHidden = windows.count <= 1
        label.isHidden = !scroll.isHidden
        refreshTitles()
        needsLayout = true
    }

    func refreshTitles() {
        label.textColor = colors.text
        add.contentTintColor = colors.text
        label.stringValue = selected?.title ?? ""
        for button in buttons {
            let active = button.sessionWindow === selected
            button.title = button.sessionWindow?.title ?? ""
            button.toolTip = button.title
            button.state = active ? .on : .off
            button.font = .systemFont(ofSize: 12, weight: active ? .semibold : .regular)
            button.colors = colors
            button.attributedTitle = NSAttributedString(string: button.title, attributes: [
                .foregroundColor: colors.text, .font: button.font ?? NSFont.systemFont(ofSize: 12)
            ])
            button.needsDisplay = true
        }
    }

    override func layout() {
        super.layout()
        if !scroll.isHidden, let button = buttons.first(where: { $0.sessionWindow === selected }) {
            stack.layoutSubtreeIfNeeded()
            stack.scrollToVisible(button.frame)
        }
    }
}
