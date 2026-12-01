# Compact titlebar double-click implementation plan

> Use superpowers:executing-plans for inline execution or superpowers:subagent-driven-development for delegated execution.

**Goal** — Match a standard macOS window when the user double-clicks a Compact title or unoccupied titlebar space.

**Architecture** — Route eligible left-button double-clicks from the strip, centered title and tab controls into one window action. Test AppKit handling against a standard titled window on the same screen before selecting a fallback. Keep the event attached to the selected native window after tab selection.

**Tech stack** — Swift, AppKit, XCTest, Zig and Xcode ReleaseLocal.

**Spec** — [Approved interaction design](../specs/2026-11-30-compact-titlebar-double-click-design.md).

## Global constraints

Use the system double-click interval and titlebar preference. Preserve click, drag, menus, buttons, and the existing Compact appearance. Build the Mac release on its verified 1.4.0 source and retain the release-plus-commit version format.

## Review focus

Check unused space inside the tab scroll view, a first click that switches native windows, double-clicks close to the drag threshold, triple-clicks, and restore geometry on the current display.

## Interaction and verification

- [x] Reproduce on an isolated Compact instance and a standard titled window. Record frames and miniaturization after each double-click under Fill, Zoom, Minimize and No Action. Restore any temporary preference and verify the original value.
- [x] Extend the tests in macos/Tests/Terminal for centered title, strip background and tab events. Cover first-click selection, a single dispatch for a double-click, and exclusions for dragging, controls and context menus.
- [x] In CompactTerminalWindow.swift, route the centered title and the empty strip through the window action before starting a drag. Check hit testing inside the scroll view so empty space reaches the same route. In CompactTabControl.swift, retain the existing mouse-up activation for the first click and dispatch the double-click exactly once.
- [x] Run the focused native tests and SwiftLint. Build ReleaseLocal. Use isolated GUI windows to verify both clicks on an initially inactive tab, fill and restore, zoom, minimization, no action, tab reordering, window dragging and the add button.
- [x] Check the candidate version and code signature, preserve the previously installed bundle, install and smoke-test a fresh instance. Report the observed behavior and any untested case.

## Verified release

Mac release `1.4.0+340e95e` passed 11 native tests, 8 GUI double-click scenarios, 9 interaction checks and 4 tests crossing an adjacent tab boundary. Two additional tests opened the installed application from /Applications. On this Mac, Zoom restored the previous frame on the second double-click. Fill retained the system-tiled frame on the second double-click, matching the standard window. The GUI tests used per-process preferences. The user's global setting remained Maximize.
