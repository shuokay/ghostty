# Compact tab interactions implementation plan

> For agentic workers: use superpowers:subagent-driven-development or superpowers:executing-plans to implement the checked tasks below.

**Goal** — Deliver the approved native titlebar and the five findings to macos after isolated validation.

**Architecture** — A compact button handles presentation and accessibility. The existing compact window routes member-title changes to the displayed strip. Drag and menu operations use the original window identity and Ghostty controllers.

**Tech stack** — Swift, AppKit, Ghostty macOS, Xcode 26.3 and the existing ReleaseLocal build.

**Spec** — [Compact Mac tab interactions](../specs/2026-11-30-compact-tab-interactions-design.md).

## Constraints and review focus

Keep 24 pt and 175 pt, use no new packages, and test on macOS 15.7.9. Preserve running terminal sessions during moves. Check background-tab menu targets, cancel after crossing the bar, selected versus keyboard-focused state, title updates from hidden group members, and custom fonts or mid-gray backgrounds.

### Presentation

- [x] Implement the approved palette, typography, path truncation, role, selected value, focus and input in `macos/Sources/Features/Terminal/Window Styles/CompactTabControl.swift`. Validate palette contrast, repeat selection and the configured font.

### Window management

- [x] Implement reorder, tear-off, transfer, cancellation and target-specific context menus in `CompactTabInteractions.swift` beside the window. Check order and identity after each operation and after cancelling.

### Strip and observation

- [x] Integrate controls and interactions in `CompactTerminalWindow.swift`. Observe each window's own title once and update the displayed member directly. Verify eight windows produce one button update for one title. Expose tab group, accessible labels, selection, single title and horizontal scrolling.

### Release

- [x] Use the existing Mac build and sign identity. Verify an isolated instance on the user's Mac with accessibility, mouse input, tab groups and terminal input. Check the staged and installed hashes, preserve a recoverable copy of the previous application, and leave live user sessions intact during replacement.

## Review and acceptance

The original review findings and the changes shipped with the approved design are listed below.

| Review finding | Implementation and check |
| --- | --- |
| Clicking the selected tab toggled its presentation off | Selection follows the native tab group. Repeated pointer activation kept one selected tab in the release application. |
| Each title change refreshed buttons on several strips | Each session observes its own title once. With eight visited AppKit windows and 64 retained buttons, a background rename wrote the title of exactly one visible button. |
| Assistive technology could not distinguish selected tabs | The strip exposes an AX tab group. Children expose radio-button roles, the tab subrole, the complete label and the selected value. Keyboard navigation and returning to terminal input were verified. |
| Native tab gestures and context actions were missing | Verified reorder, drag cancellation, tear-off into a visible drop target, drag-back from a single window, target-window frame preservation and background rename and close. The same shell PIDs received input through the moves. |
| Compact ignored the configured window-title font | Single titles and selected and inactive tabs share font resolution. Tested Menlo, Unicode path suffixes, full tooltips and a 256-value grayscale contrast sweep. |

**Validation on Apple Silicon, macOS 15.7.9, Xcode 26.3.** The ReleaseLocal app passed 26 end-to-end checks in its own GUI process. Ten Swift Testing cases passed against the actual Xcode-built Debug module. The ordinary hosted Xcode test runner exited at bootstrap on this Mac, so the test cases were executed through a standalone Swift Testing entry point. The full application built successfully and strict SwiftLint reported zero violations across the eight changed Swift files. Accessibility verification covered the native AX tree, selection values, focus and actions.

The single-window drag-back regression was verified on both revisions. In the earlier build the native three-window group formed but only the centered title appeared until switching again. The final build refreshes the source and destination after a structural edit. All three tabs appear immediately and the selected shell continues accepting input.

## Installed build

The executable at `/Applications/Ghostty.app/Contents/MacOS/ghostty` on macos has SHA-256 `14ad92d2b8b37e0a762e4ee9d1952ae7df8b1560c3d9382e674787233fa395bc`. A new instance launched directly from that path, exposed two native accessible tab controls, returned focus to the terminal and wrote its unique input receipt from the expected shell. The initial user processes survived the replacement. The prior signed application with its Finder icon was archived in `~/Developer/ghostty-b1/rollback/Ghostty-2fa8f6e4d193.zip` on macos. Its archived executable matches the pre-install SHA-256 `2fa8f6e4d1939781dcc6508880a98faa1a8e04f5cf1b1077d77a29359181e94a`.
