# Ghostty macOS Compact titlebar design

Status: cancelled by user on 2026-11-05. Product changes reverted; unfinished implementation archived locally.

## 审阅摘要

- 新增可选 Compact 样式：默认 24 pt 高、175 pt 固定标签宽，标签过多时横向滚动。
- 复用现有窗口/会话管理，自绘顶部栏；新建、关闭、切换、拖动标签和窗口恢复都纳入验证。
- 复用现有 `window-theme` 和深浅主题配对，默认保留当前 GitHub Dark 配色及黑色背景，提供可正常切换的 Light 配色。
- 提议先在你的 macOS 15.7.9 验证；其他未验证的 macOS 主版本明确回退到已有 tabs 样式。
- 同一标签组保持一种样式。配置修改后，新窗口采用新样式；在已有组内新建标签则继承该组样式。Compact 与其他样式之间暂不合并窗口组，避免丢失布局或会话。
- 独立构建测试应用，完成后将源码、测试和文档推送至 shuokay 的 GitHub；不在开发过程中覆盖正在使用的 Ghostty。
- 24 pt 原生布局可行性须先验证。光标闪烁沿用原有设置，不作为此次 Compact 外观改造的默认变更。
- 追加 macOS 链接交互：终端程序开启鼠标捕获时，⌘+左键点击链接也能直接打开；普通点击、拖动和滚轮仍交给程序。该改动独立提交和验证。

以上完整设计已获用户批准。

## Intent and confirmed requirements

Provide an optional Ghostty window style resembling iTerm2 Compact: reduce the top chrome while keeping tabs usable and predictable. The user approved the interactive mockup and chose a custom titlebar/tab strip over modifying AppKit's native tab layout.

Confirmed by the user:

- A 24 pt titlebar, with configurable height.
- Tabs have a fixed 175 pt width, independent of title length, selection and tab count.
- Overflow uses horizontal scrolling, not tab compression.
- Dark/Light changes both the window chrome and terminal content colors.
- Preserve visible window controls and a functional tabbed terminal workflow.
- Push the completed result to the **shuokay** GitHub account. The earlier spelling `shuoky` was corrected.
- The user confirmed that Command+Shift+click opens links under mouse capture and requested Command+click instead. Add this behavior on macOS without globally disabling mouse reporting.

The mockup is a visual reference, not evidence of native AppKit feasibility. Its 28/36 pt options are comparison values, not measured Ghostty defaults. User acceptance covers the visual behavior, not an implemented application.

## Baseline and current evidence

- Source baseline: Ghostty `v1.4.0`, commit `83fb95624b0439ee660c2679b43b38c8b63769cd`.
- Repository: `/home/yushugao/projects/ghostty-compact`; branch `feature/macos-compact-titlebar`.
- Build/test host: `macos`, last verified macOS 15.7.9, Ghostty 1.4.0, Apple Silicon. Xcode 26.3 was installed earlier; its selection and required tools must be rechecked before building.
- Existing `tabs` style: `TitlebarTabsVenturaTerminalWindow` uses `.unifiedCompact`, moves native tab accessories into a toolbar, and binds tab height to that toolbar.
- `TerminalController.newTab`, `closeTab`, its move/restore code and `NSWindowTabGroup` already own the window/tab lifecycle.
- `BaseTerminalController.updateColorSchemeForSurfaceTree` passes the app appearance to existing terminal surfaces through `ghostty_surface_set_color_scheme`.
- iTerm2 `v3.4.23`: `defaultTabBarHeight = 24`, `optimumTabWidth = 175`. Its preferred width can shrink when space is limited. This design deliberately fixes the width as requested.
- Current Mac user configuration has `theme = GitHub Dark Default`, `background = #000000`, `foreground = #e6edf3`, `macos-titlebar-style = tabs`, and Hack Nerd Font Mono at size 12. Both GitHub Dark Default and GitHub Light Default theme files exist in the installed application.

## Approaches considered

### 1. Modify the existing native tab strip

Keep native tab rendering and adjust AppKit views/constraints. This reuses more existing gestures, but exact height and fixed tab widths depend on internal view geometry and may be overwritten by AppKit. It is a poor fit for the user's strict width requirement.

### 2. Add a custom Compact strip — selected

Own the strip's dimensions, rendering, scrolling and hit regions; reuse Ghostty's existing windows, sessions, actions and theme engine. It provides direct control over the accepted appearance. It requires explicit integration for tab gestures, accessibility and lifecycle changes.

Do not build a second terminal renderer or replace the session model. Avoid a second independently mutable tab-order model. Custom tab controls are a projection of the existing window group.

## Proposed implementation decisions

These are engineering proposals for review, not additional requirements already selected by the user.

### Supported surface and rollout

- First supported and runtime-validated target is macOS 15 on the user's Mac.
- Add `macos-titlebar-style = compact`. Existing `native`, `transparent`, `tabs` and `hidden` behavior stays unchanged unless a shared defect must be fixed and documented.
- Quick Terminal and undecorated windows keep their existing behavior; Compact applies to normal decorated terminal windows.
- Do not advertise support on macOS 13/14/26 without testing. An explicit documented fallback to existing `tabs` on unvalidated major versions is preferable to silently breaking windows.
- Build and test a separate application bundle/configuration first. Do not overwrite the user's installed Ghostty or disconnect active shells during development.

### Configuration contract

Proposed additions:

```ini
macos-titlebar-style = compact
macos-compact-titlebar-height = 24
macos-compact-tab-width = 175
```

- Units are logical points, independent of Retina scale.
- Height is an integer in 24–48 pt; tab width is an integer in 100–400 pt. These conservative initial bounds are the builder's proposal, not native platform limits.
- Invalid numeric values produce a clear configuration diagnostic and fall back to the documented default. Do not accept zero, negative, NaN or silently use a different arbitrary value.
- Height and width apply to Compact only. Reload updates existing Compact windows without recreating terminal sessions. Changing window style applies to newly created windows, consistent with existing Ghostty behavior.
- Keep the existing `window-theme = dark | light | system | auto` and paired `theme = light:...,dark:...` mechanism. Do not add a parallel global appearance preference.
- `window-theme = dark` forces Dark independent of the system; `light` forces Light; `system` follows the system. `auto` retains existing Ghostty semantics.
- Mode is selected through the configuration and existing reload action in the first version. A new toolbar theme switch is not required; mockup buttons are demonstration controls.
- Preserve cursor style and blink preferences. The user asked why a cursor blinks but has not requested changing that behavior.

### Layout and drawing

- Implement a dedicated Compact window/view integration, with an AppKit custom view and a horizontal scrolling tab strip. Use AppKit's standard window buttons when possible.
- The entire non-fullscreen top strip is 24 pt by default, including its separator. No extra native titlebar row or hidden toolbar gutter may remain above the terminal.
- Each tab's entire frame is 175 pt, including its padding and separator. Selection, badges and hover controls must not change this width.
- Keep the left window-control region fixed, initially 78 pt as a proposal based on Ghostty's existing layout. Reserve a right-hand new-tab button and overflow navigation area.
- With few tabs, leave unused space on the right. Keep the strip visible with a single tab.
- The strip's background, selected/unselected text, selected background and focus indication derive from the effective theme. Colors in the HTML mockup are illustrative, not a mandated hardcoded palette.
- Truncate long titles with an ellipsis and expose the full title via tooltip and accessibility. Keep the close-button slot stable even when its visual affordance is hidden.
- On very narrow windows, keep controls reachable and allow the fixed-width tab viewport to clip/scroll; do not violate tab width to fill the available space. Establish and test the smallest usable window size.

### Tabs, scrolling and window actions

- The existing `NSWindowTabGroup` window list and selected window are the source of truth. Stable identities must be window/session identities rather than visible indices.
- Keep a group homogeneous in effective window style. A newly created independent window uses the current config; a new tab inherits its parent group's style even after a config reload. Restoration preserves the group's effective style on supported platforms.
- A detached tab retains its effective style. Drag/drop and merge commands may combine Compact groups with Compact groups; a Compact/native-style merge is rejected without mutating either group, with a clear unavailable action or explanation. Do not silently convert an existing live window to another class. Existing native/native merging stays unchanged. Mixed styles in a single group are outside this first version.
- New, select and close actions call the existing controller actions so close confirmations, session lifetime, undo and working-directory inheritance are preserved.
- Maintain existing tab-switch shortcuts. Keyboard navigation through the custom strip exposes selection and focus correctly, then returns terminal input focus as appropriate.
- Horizontal trackpad scrolling and explicit navigation controls reveal overflow. Newly created or keyboard-selected tabs scroll into view. A user scroll offset should persist through unrelated title/theme updates.
- Reorder tabs by dragging within a group; support detaching into a new window and moving into another Compact window using the existing underlying window/group operations. Preserve terminal processes throughout these actions.
- Background/title drag areas move the window; clicking a tab selects it. A drag handle must not steal clicks from tabs or window buttons.
- Preserve close/minimize/zoom, native fullscreen, split panes and split zoom, window activation and window restoration. The prototype's decorative traffic-light circles are not the implementation.
- Native tab overview and every native contextual menu need not be reimplemented wholesale; existing reachable commands must continue to work. At minimum expose close tab, close others, rename and move-to-new-window through the custom strip's context menu where supported by existing actions.
- Do not toggle `tabbingMode = .disallowed` as a shortcut to hiding native tabs: existing Ghostty would then create windows instead of tabs.
- The first implementation checkpoint must prove that native group management can coexist with a hidden native strip and the custom 24 pt strip. If this fails, stop and revise the architecture; do not quietly replace the session model or ship a taller bar.

### Appearance and user theme migration

- Reuse the existing app appearance → surface color scheme → theme resolution path; apply Compact colors from the resulting effective palette. Avoid a separate loop that changes app appearance based on the newly painted titlebar.
- Switching Dark/Light updates existing terminal surfaces and the custom strip without restarting shells. Preserve fonts, keybindings, proxy settings and unrelated options.
- Runtime application color sequences retain Ghostty's existing behavior. Do not promise to recolor arbitrary programs' explicit RGB output; changing the theme affects the terminal defaults and palette.
- For the user's installation, back up the active config and convert the unconditional black background/light foreground overrides into a dedicated dark theme based on GitHub Dark Default. Pair it with GitHub Light Default. This keeps the user's black Dark background while allowing a real Light mode.
- Handle config includes/load order and existing theme files before migration. Do not blindly append duplicate keys or overwrite an existing custom theme.
- Test forced Dark under a Light system appearance, forced Light under Dark, and repeated transitions. Restore any system appearance changed for a test.

## Verification and acceptance

### Additional input behavior: Command-click under mouse capture

- Ordinary Command+left-click on a recognized URL or OSC 8 hyperlink opens it even while tmux or another terminal application captures the mouse. Keep the existing Command+Shift bypass working.
- Only intercept the link-opening gesture on macOS. Non-link clicks, normal selection, application mouse input, wheel scrolling, right-click and middle-click retain their existing semantics.
- Track an intercepted press across motion and release, including dragging off the link or releasing Command before releasing the mouse. Do not send an orphan release or drag to the terminal application. Do not accidentally open a different link on release.
- Refresh hover detection when Command changes, including when the pointer is stationary. Respect existing URL/OSC 8 enablement settings and platform link-opening behavior.
- Upstream PR [ghostty-org/ghostty#14849](https://github.com/ghostty-org/ghostty/pull/14849) addresses this exact behavior. As checked on 2026-11-04 it is open and unmerged, with head `efff3c72b4f630c47b1cdc584b4b4b8e7f0e903b`. It changes `src/Surface.zig`; the pinned v1.4.0 source lacks the bypass.
- Review and adapt that patch rather than assuming it is merged or fully validated. Preserve upstream authorship if reusing its code. Add regression checks for paired events, modifier changes, hover refresh, URL/OSC 8 handling, non-link clicks and Linux behavior.
- Ship this as a separate source commit in the same custom Ghostty branch, with explicit test evidence. It must work with existing titlebar styles as well as Compact. Rebuild the Zig library before the macOS app.

### Configuration and layout tests

- Parse valid/invalid values and defaults; check that existing titlebar styles retain their configuration behavior.
- Test tab frame calculations for 1, 3 and 8+ tabs, long/short titles, active/inactive/hover states and narrow/wide windows. Width is exactly the configured value; default is 175 pt.
- Test scrolling to active/new tabs, reorder effects, stable IDs, title updates and removal of a tab outside the viewport.
- Theme mapping tests cover explicit Dark, Light, system changes and updates to existing surface trees.

### Native integration evidence

- Compile the Zig library when shared configuration changes, then build the app using `macos/build.nu` as required by the repository.
- Run focused Zig configuration tests and macOS unit/UI tests appropriate to the changed components. Do not claim the full upstream suite passed if only focused tests ran.
- Measure native titlebar bounds and terminal content origin in logical points. Default total top chrome is 24 pt; no content row may be covered. Measure a tab frame as 175 pt at available backing scales.
- Exercise new/close/select, prompts for running processes, keyboard focus, scrolling, reorder, tear-off, cross-window moves, native fullscreen enter/exit, minimize/restore, split/zoom, resize and app window restoration. Do not close the user's real sessions for tests.
- Check text contrast, active-window indication, VoiceOver labels/selection and accessible actions; controls must remain hit-testable at 24 pt.
- Check that observers do not accumulate across layout/theme updates and that repeated changes do not cause leaks or continuous relayout. Numeric performance budgets are left to the builder based on baseline measurements.
- Browser prototype validation already established the intended CSS geometry and interactions only. It does not satisfy native acceptance.

## Delivery and GitHub

- Deliver focused source commits, tests, configuration examples, build instructions, screenshots/native measurements and a report separating verified behavior from limitations.
- Keep generated binaries, credentials, private configurations and browser session keys out of Git history.
- Push branch `feature/macos-compact-titlebar` to a Ghostty repository owned by **shuokay**. Prefer an existing authorized `shuokay/ghostty` fork; otherwise create that fork if supported by the authenticated account. Do not push to another account or to the upstream repository.
- An unauthenticated public API lookup returned Not Found for `shuokay/ghostty`; this does not establish whether a private repository exists. Check authenticated repository access before choosing the destination.
- No force-push, upstream PR, release publication or overwrite of existing remote work is part of this delivery.
- Verify the remote branch SHA after pushing. If authentication blocks delivery, retain local commits and report the exact remaining action; never report a successful push without verification.
- Provide a separate built test application and reversible installation instructions. Replacing the running installed app is a later deployment step after validation, not an implicit part of code publication.

## Non-goals and unacceptable outcomes

- No iTerm2 port, terminal-renderer rewrite, Linux UI redesign or AI integration. The scoped mouse-input change above is included.
- No strict pixel-identical imitation of all iTerm2 decorations.
- No silent tab shrink/stretch, persistent extra titlebar row, black background forced into Light mode, lost sessions on theme switch, or broken native tab lifecycle accepted as a visual compromise.

## Builder discretion and remaining uncertainty

- The builder selects concrete class boundaries, observer lifecycle, view implementation details, test harnesses and hit-region refinements within the accepted behavior.
- Native strip suppression and 24 pt integration remain to be proven on macOS 15. This is an explicit implementation checkpoint, not a confirmed capability.
- The exact build toolchain and signing setup must be verified against the pinned source. Local ad-hoc signing is acceptable for the test build; do not claim Apple notarization.
- Design approval is the next gate. After approval, write the implementation plan before changing product code.

## Builder review disposition

The independent builder check identified one material ambiguity: reloading the titlebar-style configuration could otherwise create mixed-style tab groups. The document now specifies inheritance from an existing group, style-preserving detachment/restoration and no Compact/native group merging. This is an engineering proposal surfaced for approval, rather than an additional user requirement. No product code was changed during review.

## References

- `src/config/Config.zig`
- `macos/Sources/Ghostty/Ghostty.Config.swift`
- `macos/Sources/Features/Terminal/TerminalController.swift`
- `macos/Sources/Features/Terminal/BaseTerminalController.swift`
- `macos/Sources/Features/Terminal/Window Styles/TerminalWindow.swift`
- `macos/Sources/Features/Terminal/Window Styles/TitlebarTabsVenturaTerminalWindow.swift`
- `macos/Sources/Features/Terminal/Window Styles/HiddenTitlebarTerminalWindow.swift`
- [iTerm2 3.4.23 settings](https://github.com/gnachman/iTerm2/blob/v3.4.23/sources/iTermAdvancedSettingsModel.m)
- [iTerm2 3.4.23 Compact layout](https://github.com/gnachman/iTerm2/blob/v3.4.23/sources/PseudoTerminal.m)
- [Approved visual mockup](http://127.0.0.1:8080/artifacts/ghostty-compact-preview-20261104/)
