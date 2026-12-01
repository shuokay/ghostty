# Ghostty Compact B1 native implementation plan

**Goal:** Evaluate the approved B1 mockup against native macOS window layout.
**Architecture:** Start with the Ventura tabs path: unifiedCompact toolbar, centered title, right-hand native tab accessory. Measure using logical AppKit points.
**Spec:** B1 interactive mockup, artifacts/ghostty-compact-b1/index.html on the 8080 documentation site.

- Exercise a separate AppKit process on macOS 15 using native tab groups and a compact toolbar. Inspect titlebar height, traffic lights, tab widths and content position as the group grows and shrinks. Test a width cap and small toolbar controls.
- Compare the observed dimensions with 24 pt and 175 pt. Escalate the choice between accepting AppKit dimensions and replacing its tab strip if native layout diverges.
- After that decision integrate the selected layout as an opt-in Ghostty style and verify session switching, closing, overflow and appearance in the application.
