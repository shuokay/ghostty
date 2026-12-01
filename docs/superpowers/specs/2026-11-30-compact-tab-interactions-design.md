# Compact Mac tab interactions

The user approved the [interactive comparison](http://127.0.0.1:8080/artifacts/ghostty-compact-b1/ux-review/index.html) for native implementation, verification and installation on macos. The five code-review findings are part of acceptance.

Keep the existing 24 pt strip and 175 pt tabs. Use the terminal background and gently tint the selected tab. On black the selected fill is #0B0B0B. Use brighter semibold text for the selection, quieter text for other tabs and short one-device-pixel dividers. Keyboard focus has its own indicator, with a second selection cue when Increase Contrast is enabled. Preserve useful suffixes in long paths and expose the full title. Respect the configured window-title font for both centered titles and tabs.

Use native window and tab group identities for selection, transfers and contextual actions. Present each mouse or keyboard target consistently to Accessibility. A title change on a single window updates that member on the visible strip. Reorder within a strip, detach into a window, and transfer into another Compact window while preserving the terminal process. Escape cancels. Context menus target the clicked member and reuse Ghostty close-confirmation and undo behavior. The approved preview demonstrates transfers between Compact groups.

The alternative of using the stock AppKit tab strip hands sizing and drawing back to the system. The chosen approach retains the custom strip and reuses the existing AppKit windows and Ghostty controllers. The macOS 26 system-tabs fallback is outside this change.
