# Compact titlebar implementation plan

Status: cancelled by user on 2026-11-05. Code changes reverted; local archive preserves work. No GitHub push occurred.

> Use superpowers:executing-plans inline, with a fresh final review. User approved implementation and publication.

**Goal:** Optional 24 pt custom titlebar, fixed 175 pt tabs, coordinated appearance and Command-click links under mouse capture.
**Architecture:** CompactTerminalWindow and an AppKit CompactTabBar project NSWindowTabGroup, retaining TerminalController actions and session ownership. Hide native chrome, preserve a single custom content inset, and use existing theme machinery.
**Tech Stack:** Swift/AppKit, Zig 0.17.x, Xcode 26.3, macOS 15.7.9.
**Spec:** docs/superpowers/specs/2026-11-04-macos-compact-titlebar-design.md

## Global Constraints

Work only on the dedicated feature branch. Preserve live app and shells. No binaries or private config in Git. Default height24 (24–48), width175 (100–400); no width compression. Unknown OS major versions fall back to tabs. Same-group style inheritance, no mixed Compact/native merges. Build library before app when Zig changes. Push only to shuokay, no upstream PR. All runtime claims need measured evidence.

## Review Focus

Native titlebar leaves hidden inset; group observers leak; reload/restore creates mixed window classes; dragging releases into wrong group; input modifiers change before release. Tests below cover these; manual native evidence remains essential.

### Task 1: Native feasibility and baseline

**Files:** docs/superpowers/reports/2026-11-04-compact-validation.md; macos/Tests/CompactWindowTests.swift.
**Interfaces:** Native NSWindowTabGroup remains authoritative with custom24pt top content, hidden native strip and standard buttons.
- [ ] Mirror dedicated source to Mac, build baseline with zig build -Demit-macos-app=false then macos/build.nu. Expected: successful compilation; independently isolate upstream/toolchain failures.
- [ ] Run AppKit probe with two tabbed windows and assertions for group membership, selection and24pt content inset. Expected: all assertions pass before product integration.
- [ ] Record metrics and commit evidence.

### Task 2: Configuration

**Files:** src/config/Config.zig; macos/Sources/Ghostty/Ghostty.Config.swift; macos/Tests/CompactWindowTests.swift.
**Interfaces:** MacTitlebarStyle.compact; macosCompactTitlebarHeight:Int(default24); macosCompactTabWidth:Int(default175).
- [ ] Add failing compact titlebar Zig tests: defaults24/175, bounds24/48 and100/400, invalid0/negative/out-of-range diagnostics/defaults; existingstyle parsing unchanged. Run zig build test -Dtest-filter='compact titlebar' -Demit-macos-app=false; expected failure before implementation.
- [ ] Implement enum/fields/validation/accessors; run same tests green; rebuild library and commit.

### Task 3: Compact native UI

**Files:** new CompactTerminalWindow.swift and CompactTabBar.swift under macos/Sources/Features/Terminal/Window Styles; TerminalController.swift; TerminalWindow.swift; TerminalView.swift; new Compact nib; restoration code; macos/Tests/CompactWindowTests.swift.
**Interfaces:** CompactTabBar.refresh(windows:[NSWindow],selected:NSWindow?) projects stable window IDs; height/width read from Task2. Creation captures effective style, tabs inherit parent style, restoration retains it.
- [ ] Write failing tests for1/3/8tabs with175ptwidth,24ptheight, narrow viewport, scroll-to-selected, offsetpreservation ontitlechange, removal andselection. Run native tests and observe failure.
- [ ] Implement custom AppKit strip, observer lifecycle, accessible buttons/title/selection, native controls and exactcontentinset.
- [ ] Integrate Compact nib/style with supported-version fallback, inheritedstyle, restoration and mixedstyle merge rejection. Add failing tests before behavior and run green.
- [ ] Implement existing controller actions for new/select/close/contextmenu, drag reorder/detach/crossCompact moves, keyboard focus and overflow navigation. Exercise real group transitions/cancellation.
- [ ] Run macos/build.nu --action test and build; document upstream failures separately; commit.

### Task 4: Command-click

**Files:** src/Surface.zig; input gesture helper/tests if needed.
**Interfaces:** Mac-only recognized linkpress latch, matching release identity; ordinary mouse reporting unchanged.
- [ ] Inspect pinned PR14849 and preserve attribution if reusing. Add failing tests for modifier loss, drag-off/different-link release, orphan events, right/middle/nonlink andLinux.
- [ ] Implement patch, focused tests green, rebuild library; separate commit.

### Task 5: Verification and delivery

**Files:** docs/compact-macos.md; examples/compact-macos.conf; docs/superpowers/reports/2026-11-04-compact-validation.md.
**Interfaces:** Existing window-theme + pairedthemes; separate testbundle/config; GitHubfeaturebranch.
- [ ] Build isolated app. Verify forceddark/light across existing surfaces, repeatedreload andunchangedsessions. Back up liveconfig before any migration; move dark overrides into dedicateddarktheme, not global light overrides.
- [ ] Measure24ptchrome/175pttabs; exercise overflow, resize, drag/tearoff/move, closeprompts, fullscreen,minimize,splits,restore,accessibility and capturedURL/OSC8. Record exact coverage/limitations and screenshots.
- [ ] Run final build/tests/lint/diffcheck; commit docs. Fresh wholebranchreview via requesting-code-review; reproduce/fix important findings with tests.
- [ ] Push authorized branch to shuokay/ghostty and verifyremoteSHA when accountaccess permits. If external access missing, retain reviewablecommits and stateexactblocker. Telegramnotification afteractualcompletion.

## Execution rulings

Dedicated clone on featurebranch is already isolated; no additionalworktree needed. User approval authorizes execution without a redundant planning checkpoint. Builddependencies are installed. GitHub SSH identity is shuokay but repository/API access is not yet available; finish reviewable work before requesting missing access.
