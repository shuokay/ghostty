import AppKit
import Testing
@testable import Ghostty

@MainActor
struct CompactTabControlTests {
    @Test func selectedTabIsStableAndAccessible() {
        let button = CompactTabButton(frame: NSRect(x: 0, y: 0, width: 175, height: 24))
        let title = "~/projects/ghostty/worktrees/feature-keyboard-navigation"
        button.configure(title: title, font: nil, selected: true, colors: CompactColors(background: .black), mark: nil)
        var activations = 0
        button.onActivate = { _ in activations += 1 }

        button.performClick(nil)
        #expect(button.accessibilityPerformPress())
        #expect(activations == 2)
        #expect(button.state == .on)
        #expect(button.accessibilityRole() == .radioButton)
        #expect(button.accessibilitySubrole() == .tabButtonSubrole)
        #expect((button.accessibilityValue() as? NSNumber)?.boolValue == true)
        #expect(button.accessibilityLabel() == title)
        #expect(button.toolTip == title)
        button.configure(title: title, font: nil, selected: false, colors: CompactColors(background: .black), mark: nil)
        #expect((button.accessibilityValue() as? NSNumber)?.boolValue == false)
    }

    @Test func customFontAndPathSuffixSurviveTruncation() throws {
        let configured = try #require(NSFont(name: "Menlo", size: 16))
        let font = CompactTitlePresentation.font(configured, weight: .semibold)
        #expect(font.familyName == configured.familyName)
        #expect(font.pointSize == 12)
        let title = "~/src/worktrees/long-repository-name/构建-👩🏽‍💻-release"
        let displayed = CompactTitlePresentation.displayTitle(title, fitting: 150, font: font)
        #expect(displayed != title)
        #expect(displayed.hasSuffix("构建-👩🏽‍💻-release"))
        #expect((displayed as NSString).size(withAttributes: [.font: font]).width <= 150)
        #expect(CompactTitlePresentation.displayTitle("devtmp · zsh", fitting: 150, font: font) == "devtmp · zsh")
        let label = NSTextField(labelWithString: "")
        CompactTitlePresentation.configure(label, title: title, font: configured, color: .black, width: 150)
        #expect(label.font?.familyName == configured.familyName)
        #expect(label.toolTip == title)
        #expect(label.accessibilityLabel() == title)
    }

    @Test func clickAndDragDispatchToDifferentActions() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 40),
                              styleMask: .borderless, backing: .buffered, defer: true)
        let button = CompactTabButton(frame: NSRect(x: 0, y: 0, width: 175, height: 24))
        window.contentView?.addSubview(button)
        button.configure(title: "zsh", font: nil, selected: true, colors: CompactColors(background: .black), mark: nil)
        func mouse(_ type: NSEvent.EventType, x: CGFloat,
                   flags: NSEvent.ModifierFlags = [], count: Int = 1) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 12), modifierFlags: flags,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: count, pressure: 1))
        }
        var activations: [Bool] = []
        var drags: [NSEvent] = []
        var menus = 0
        button.onActivate = { activations.append($0) }
        button.onDrag = { drags.append($0) }
        button.onMenu = { _ in menus += 1; return nil }

        button.mouseDown(with: try mouse(.leftMouseDown, x: 10))
        button.mouseDragged(with: try mouse(.leftMouseDragged, x: 12))
        button.mouseUp(with: try mouse(.leftMouseUp, x: 12))
        #expect(activations == [false])
        #expect(drags.isEmpty)
        #expect(button.state == .on)
        button.mouseDown(with: try mouse(.leftMouseDown, x: 10))
        let thresholdEvent = try mouse(.leftMouseDragged, x: 15)
        button.mouseDragged(with: thresholdEvent)
        button.mouseDragged(with: try mouse(.leftMouseDragged, x: 25))
        button.mouseUp(with: try mouse(.leftMouseUp, x: 25))
        #expect(drags.count == 1)
        #expect(drags.first === thresholdEvent)
        button.mouseDown(with: try mouse(.leftMouseDown, x: 10, flags: .control))
        button.mouseUp(with: try mouse(.leftMouseUp, x: 10))
        button.rightMouseDown(with: try mouse(.rightMouseDown, x: 10))
        #expect(menus == 2)
        #expect(activations == [false])
        let other = NSWindow()
        button.sessionWindow = other
        button.mouseDown(with: try mouse(.leftMouseDown, x: 10, count: 2))
        button.mouseUp(with: try mouse(.leftMouseUp, x: 10, count: 2))
        #expect(activations == [false, false])

        let neighbour = CompactTabButton(frame: NSRect(x: 175, y: 0, width: 25, height: 24))
        window.contentView?.addSubview(neighbour)
        var neighbourActivations = 0
        neighbour.onActivate = { _ in neighbourActivations += 1 }
        // Deliver both events to the original button, as AppKit can do for a second click.
        button.mouseDown(with: try mouse(.leftMouseDown, x: 180, count: 2))
        button.mouseUp(with: try mouse(.leftMouseUp, x: 180, count: 2))
        #expect(neighbourActivations == 1)
        button.mouseDown(with: try mouse(.leftMouseDown, x: 174, count: 2))
        button.mouseUp(with: try mouse(.leftMouseUp, x: 176, count: 2))
        #expect(neighbourActivations == 1)
    }

    @Test func focusedKeyboardNavigationAndActivationUseKeyboardIntent() throws {
        let button = CompactTabButton(frame: NSRect(x: 0, y: 0, width: 175, height: 24))
        var keys: [UInt16] = []
        var activations: [Bool] = []
        button.onNavigate = { keys.append($0); return true }
        button.onActivate = { activations.append($0) }
        for code: UInt16 in [123, 124, 115, 119, 36, 49, 76] {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code))
            button.keyDown(with: event)
        }
        #expect(keys == [123, 124, 115, 119])
        #expect(activations == [true, true, true])
    }

    @Test func keyboardAndAccessibilityMenusTargetTheFocusedControl() throws {
        class Menu: NSMenu {
            var popups = 0
            weak var anchor: NSView?
            override func popUp(positioning item: NSMenuItem?, at location: NSPoint, in view: NSView?) -> Bool {
                popups += 1
                anchor = view
                return true
            }
        }
        let button = CompactTabButton(frame: NSRect(x: 0, y: 0, width: 175, height: 24))
        let menu = Menu()
        button.onMenu = { event in event == nil ? menu : nil }
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift, .function],
            timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: 109))
        button.keyDown(with: event)
        #expect(button.accessibilityPerformShowMenu())
        #expect(menu.popups == 2)
        #expect(menu.anchor === button)
    }

    @Test func paletteMaintainsTextContrastOnGrayBackgrounds() throws {
        func luminance(_ color: NSColor) throws -> CGFloat {
            let rgb = try #require(color.usingColorSpace(.sRGB))
            func linear(_ value: CGFloat) -> CGFloat {
                value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
        }
        let black = CompactColors(background: .black)
        let selected = try #require(black.selectedTab.usingColorSpace(.sRGB))
        #expect(abs(selected.redComponent * 255 - 11) < 0.01)
        for byte in 0...255 {
            let gray = CGFloat(byte) / 255
            let colors = CompactColors(background: NSColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
            for foreground in [colors.text, colors.secondaryText] {
                let ink = try luminance(foreground)
                for background in [colors.bar, colors.selectedTab] {
                    let surface = try luminance(background)
                    #expect((max(ink, surface) + 0.05) / (min(ink, surface) + 0.05) >= 4.5)
                }
            }
        }
    }
}
