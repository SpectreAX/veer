# Design specification

Veer should feel like a first-party Mac app. This file gives the priorities, the visual rules and the
deviations. Token values are in [Design/TOKENS.md](Design/TOKENS.md) and Veer's styles and custom
components in [Design/COMPONENTS.md](Design/COMPONENTS.md); these three files are the only source of
truth for visual rules. How the rules were reached, with measurements and dropped approaches, is in
[docs/reviews/design-rationale.md](docs/reviews/design-rationale.md).

## Priorities

1. Native usability
2. Platform consistency
3. Accessibility
4. Information hierarchy
5. Visual refinement
6. Brand expression

Brand expression must not damage native usability.

## Window

- Standard window controls, resizing and full screen.
- Minimum 860 × 560, default 1080 × 720 (`Metrics`). Below 1100 wide the layout goes compact.
- The empty space in the top row moves the window; a double click follows the system setting.
- Full screen is the system's. The top row stays, and the sidebar button moves into the place of the
  window buttons, which the system shows with the menu bar when the pointer reaches the top.
- The Agent can also be in a window of its own (experimental, `AgentWindow`): a standard `Window`
  scene, not a panel, with its own corners, shadow, traffic lights, resizing, minimize, full screen and
  Stage Manager. Default 520 × 720, minimum 380 × 420 below the toolbar. It first opens on the main
  window's screen, beside the main window or over its trailing edge, wholly on screen; its frame is
  saved and put back on a screen when a display goes. Always on Top is in the Window menu, off by
  default, and raises only this window (`NSWindow.level`). It stays out of state restoration and the
  main window's tabs. One process and one Dock icon.

## Navigation

- `NavigationSplitView` sidebar in two groups: Proxy and AI.
- `⌘1`–`⌘5` switch the sidebar's pages. Tools has subpages with a back button and `⌘[`. Important
  commands are also in the menu bar.
- The Agent panel is a floating glass surface of its own beside the page (continuous 16 pt corners, regular Liquid Glass on macOS 26 and later, the regular material with a hairline edge before it; no fill, edge or shadow of Veer's on the glass), below the toolbar's row and 8 pt clear of it, the window's edges and the page. It is laid out with the page by one SwiftUI layout. Opening
  and closing animate both together on one spring; the window keeps its size.
- The panel's motion (`PanelRevealStack`): the page lays itself out from its real width at every frame;
  the panel, laid out once at its full width, is pushed in from past the trailing edge by a transform,
  its leading edge on the page's trailing edge. Page and panel ignore the pointer during motion.
  Nothing structural changes mid-motion: the panel is built ahead and kept beneath the page (except on
  the Agent page), the pointer and arrangements are set in the turn before, input and focus after.
  Responsive arrangements blend with the width (`ArrangementBlend`); only the large lazy node grids
  (`SteadyColumns`, `SteadyGrid`) hold their column count through it. The panel draws above the page
  while open or moving and beneath it when closed. Reduce Motion switches at once.
- The Agent is hidden, docked (the panel) or detached (its window), one at a time
  (`AgentPresentation`). The panel header's "Open in Separate Window" closes the panel with its usual
  motion and shows the same conversation in the window; "Dock to Main Window" in the window's toolbar
  closes the window and opens the panel the same way. Nothing is re-sent: both show one `AgentStore`.
  Closing the window hides the Agent; the toolbar's Agent button brings an open window forward, or the
  last place back. While detached, the Agent page shows a pointer to the window in place of the
  conversation, so only one conversation and one composer are ever on screen.
- The Proxies page's top-row switch has three views: grid, map and App Routing. App Routing works
  with the core stopped, so the switch is available whenever there is a profile.

## Menu bar

- A standard menu (`MenuBarExtra` in its menu style), so it takes the system's own look: the native
  material and Liquid Glass on macOS 26 and later, the standard menu on macOS 14. Veer draws no panel
  of its own there.
- It holds status and the switches people reach for most: the profile and state, live rates while
  running (and beside the mark, when asked), Start or Stop, System Proxy, TUN, the mode, the main
  group's node in use, the profile (with more than one) and Open Veer. Anything longer belongs in the
  main window. There is no AI input in the menu bar: the Agent needs room to show what it will change.

## Stopped and empty states

- With the core stopped, the main window alone must reach switching profiles, managing profiles,
  per-app routing, and import and export, without starting the core or going through the menu bar:
  none of these needs a running core, and a stopped core is when people fix their setup.
  `CoreNotRunningView`, `ToolsView` ("数据"), and the title's `ProfileMenu` all open Manage
  Profiles without starting the core.
- Pages that need the core say so in their own empty state, with Start as the way on (`CoreNotRunningView`).

## Sheets and reading width

- Sheets come in three widths: a compact editor 480 pt, list management 520–560 pt, a wide editor
  680–760 pt. A new sheet takes the tier of what it does, so sheets of a kind open at one size.
- Long reading content stays within `Metrics.readingWidth` (760 pt), as lines much longer than that
  are hard to follow. `DNSView` and `RouteTestView` use 720 pt today; they are to be unified later.

## Toolbar

- The menu bar shows Veer's own mark, the app icon's route and branch without its body, as a template image the system tints (`MenuBarMark`); it is dimmed while the core is not running.
- Icon-only buttons have accessibility labels and tooltips.
- Controls are grouped by what they do, each group in its own glass, and at most three groups: up to
  two for the page, with search on its own, then the Agent toggle and start/stop together.
- The last group stays fixed. On a page switch a group that comes or goes fades and blurs in place,
  glass and all, the same way in and out; one that stays springs to its new width.
- The profile's name under the title is the profile menu, as the HIG places a document menu.
- A toggle in the toolbar fills when on, and says its state to VoiceOver.
- Search is `⌘F`, the system's Edit › Find › Find…: the Edit menu keeps the system's text editing
  group (`TextEditingCommands`: Find, Spelling and Grammar, Substitutions, Transformations, Speech),
  and Find… reaches the page's search field through the responder chain when no text view takes it.
  Esc clears the search and leaves the field.

## Typography

System fonts and semantic text styles. Code and logs use `Typography.code` and `codeSmall`.

## Color

- Semantic system colors and `VeerUI` tokens only. Check light and dark.
- Never carry meaning by color alone: `StatusKind` is always icon plus text.
- Colors Veer chooses are at least 4.5:1 for text, measured from real renders where glass is involved, as it lightens what it
  is tinted with. Green behind a label or check is `accentFill` with `onAccent`; green as text or a
  glyph on the page is `veerAccent`. They differ in dark, as no one green does both. Green text on Liquid Glass (a toast's Retry or Undo) is `accentOnGlass`: the glass lightens `veerAccent` to 3.9:1 in light.
- Green is for small areas: primary actions, the node in use, written state. System controls such
  as segmented pickers keep the system's own colors.

## Materials

- Glass belongs to controls and navigation; content panels (`panel()`) stay solid, as content on glass
  loses contrast. The Agent panel is the one large glass surface, a floating helper beside the page on
  every system, like the toolbar's groups.
- Inside the Agent panel only the composer has glass of its own: messages, cards and suggestions keep
  solid or semantic fills, since glass on glass muddies both. From macOS 26 the conversation draws no
  color of its own on the panel's glass; the header (with a suggestion, when one shows) and the
  composer are its two bars, each on glass of its own.
- The panel's bars are glass edge to edge, and the button back to the newest turn floats over the
  conversation: macOS draws a full-width separator at a bar unless glass reaches close to its edges.
  The Agent page, whose composer stops at the reading width, keeps a plain inset over a fade of the
  page's own color.
- The composer's buttons are system buttons: its option controls and Stop are `secondaryAction()`
  circles, Send is `primaryAction()`, and web search is a `Toggle` in the button style that fills with
  `accentFill` when on, so it shows and says its state. Only full access colors its symbol (warning);
  each mode has its own symbol as well.
- The composer is one regular glass shape over the field, its controls and padding. In the panel from
  macOS 26 it sits in a bottom `safeAreaBar`, so the conversation scrolls on beneath it with the
  system's soft edge. Its rim and shadow are the system's and Veer adds none, as the system's own
  already reads as one floating control.
- Under the composer the conversation's lines and cards soften in proportion to how much of each is
  covered (`SoftenedUnderComposer`), because regular glass shows sharp text behind it and the API has
  no blur control. Nothing of Veer's is drawn on or behind the glass, so it follows the window's state
  (flatter when inactive), the appearance, Reduce Transparency, Increase Contrast and the system's
  Liquid Glass setting. Before macOS 26 it is the regular material in a safe-area inset, over a fade of
  the page's color.
- Page code uses `primaryAction()`, `secondaryAction()`, `floatingPanel()` and `glassSurface(in:)`,
  which fall back to standard styles on macOS 14 and 15. It does not call `glassEffect`
  (`no_glass_outside_veerui`) or draw shadows of its own (`no_shadow_outside_veerui`).

## Motion

Every curve is a `Motion` token (`quick`, `standard`, `panel`, `toolbar`, `ripple`, `step`), or a
documented spring added there; the `no_literal_animation` lint rule keeps curves out of page code.
With Reduce Motion on, only fade:

- A change of color or opacity, such as a hover, press or state fade, may keep `Motion.quick` as it is,
  as `Chip` and `ToolbarCapsuleButtonStyle` do: a fade is what Reduce Motion leaves.
- Anything that moves, scales, changes size, expands or collapses, or scrolls goes through
  `Motion.unlessReduced(_:_:)`, so it switches at once under Reduce Motion: the undo toasts appear
  without rising, the conversation jumps to its newest turn, and the onboarding step mark changes
  width at once (2026-11-22).
- `CoreStateRing` around the Overview's start button turns once in 1.1 s while the core starts, and its
  ripple takes 0.6 s: state feedback, not a transition, with a steady ring and no ripple under Reduce
  Motion.

## Components and interaction

- The Overview's big start button is the page's primary action (prominent) while the core is
  stopped or has failed; while it runs, Stop is a secondary action, as the toolbar's is, since it cuts
  every connection (2026-11-22).
- Prefer `Button`, `Toggle`, `Picker`, `List`, `Table`, sheets, alerts and context menus.
- One primary action per page.
- Runtime actions run at once and can be undone. Config changes need an Apply click on a diff card.
- Destructive actions use the standard confirmation pattern.

## Language

Simplified Chinese is the source text and English translates it, in `.strings` files. Layouts must
hold both: English runs longer.

## Documented deviations

Each entry is a known, deliberate departure from the system default. Reviews should not report one
as a violation unless its reason no longer holds. Anything not listed here is not excused.

| Deviation | Why | Where |
|---|---|---|
| The system toolbar stays empty and the controls float above it | With items in `NSToolbar`, opening the sidebar pushes them into the `»` overflow, and they jump instead of animating between pages | SPEC 5, `PageToolbar`, `ToolbarCapsule` |
| App Routing's rule detail sits below the list, and opens in a sheet ("Details…") when the window is too short for both | An inspector beside the list would take the width the exit menus and the Agent panel need; the list keeps at least 150 pt | SPEC 5.3.1, `AppRoutingView` |
| The window has no toolbar at all in full screen | AppKit moves a toolbar to a window of its own in front of the content, which covers the floating controls, and entering full screen shows it again if it is hidden | SPEC 5, `EmptyWindowToolbar` |
| The page title and profile menu sit on one glass capsule in the top row | Veer draws its title over the window rather than in the system toolbar it leaves empty, so the system gives it no backing, and the soft scroll edge alone leaves text scrolling under it readable. The capsule is the toolbar capsules' regular glass and 40 pt height, so the row reads as one set of controls ([rationale](docs/reviews/design-rationale.md#the-page-title-capsule)) | SPEC 5, `MainView.pageTitle` |
| Proxies' add button shares a glass group with the view controls | A group of its own would make four, and the HIG asks for at most three | SPEC 5, `ProxiesView` |
| Own glass switch instead of a segmented picker in the top row | Outside a real toolbar, which Veer leaves empty, the system's picker draws its own track instead of glass. The selection is a neutral interactive glass capsule on macOS 26 (and a clear glass lens when scrubbed), with a neutral shape fallback on macOS 14, so it does not use the system accent | SPEC 5, `GlassSwitch` |
| Back button floats in the top row instead of `NavigationStack` | A stack's back button belongs to the system toolbar, which Veer leaves empty | SPEC 5, `MainView` |
| "Later" instead of "Cancel" in the TUN helper alert | It puts the install off rather than calling anything off, and Esc still works. The wording is the product owner's | SPEC 4.1, `HelperPrompt` |
| Sidebar selection stays in the accent color when the focus moves | Pages put the cursor in their own field, and the system's dimming then flashes between two looks on every click. The product owner asked for one look | SPEC 5, `selectionHighlight` |
| Own search field instead of `.searchable` | Several `.searchable` pages crash `NSToolbar` with a duplicate identifier on page switch (1.0.3 crash) | SPEC 5, `ToolbarSearchField` |
| Sidebar hides and shows by moving the native split view's divider, not through `NavigationSplitView`'s own collapse | Its collapse reused a stale page image, and reversing it mid-way in an 860-wide window grew the window to 1040. SwiftUI has no control of the divider, so `SidebarAnimator` drives the split view item it already has; with Reduce Motion it switches at once. While it moves, the page is told so as for the Agent panel (`PanelMotion` through `SidebarMotion`), so responsive arrangements blend instead of swapping between two frames at a breakpoint. With the Agent panel open, the room it and the page share follows the divider frame by frame (`SidebarAnimator.liveWidth`), and the page is told its real change: the sidebar's width less what a small window takes from the panel. Taken from where the sidebar was going, the panel changed width in the first frame, and the cards stopped short of their resting arrangement and snapped at the end. The animator connects from the detail column, which stays while the sidebar is collapsed | `SidebarAnimator`, `MainView`, `SidebarMotion` |
| Agent panel and page share one custom SwiftUI layout with an animatable reveal value, instead of a split view | No system container animates a trailing panel with the page on one curve: the inspector could crash on rapid reversal, and an AppKit divider or a growing window hitched or jumped. Behaviour under Navigation; history in the [rationale](docs/reviews/design-rationale.md#panelrevealstack-the-agent-panels-motion) | `PanelRevealStack`, `MainView` |
| Plain Agent column instead of `.inspector` | `NSSplitViewController` throws if the inspector changes mid-animation (crash on 2026-10-30) | `AgentPanelColumn` |
| Veer green tint instead of the system accent color | Brand color, used only on small areas. Custom accent colors are out of scope for v1 | `Color.veerAccent` |
| Fixed chart palette | Categorical colors need stable, color-blind-checked pairs that the system colors do not give. Every chart has a legend with exact counts | `ChartPalette` |
| `.strings` instead of String Catalog | Chosen before Xcode was installed; the existing localization and checks still use it, and a migration is not scheduled | SPEC 9 |
| The Agent window's title is a menu in its toolbar, with the window title hidden | `toolbarTitleMenu` shows no menu on a Mac window that is not a document's. The menu lists recent conversations, as the panel's header does; the window keeps its title for the Window menu and VoiceOver | `AgentWindow` |
| The Agent window's top edge is the system toolbar's own (a band and a separator), not the main window's soft edge | Hiding the toolbar's background to match lost the edge effect, and a bar of Veer's under it pushed the toolbar's items into the overflow menu. Seen only in inactive windows so far | `AgentWindow` |
| In the Agent window the composer spans the window's width while turns stay at the reading width | A composer bar narrower than its window leaves the bar's sides bare, and the system draws its separator across the window | `ConversationView` |
| Edit → Undo in the Agent window does not reach routing changes | They are on the main window's undo manager, and a SwiftUI window's own cannot be swapped for it. The window's toolbar Undo, the turn's Undo and `/undo` take them back; the main window's ⌘Z still does | `AgentWindow`, `ReversibleChanges` |
| Carbon `RegisterEventHotKey` for global shortcuts | The only system API for them without a third-party library. Unbound by default | SPEC 8, `HotKeys` |
| `LazyPullDown`: `NSPopUpButton` instead of a SwiftUI `Menu` for the groups' node-in-use menus | A SwiftUI `Menu` builds every item on each update of its view; with many groups of a few hundred nodes, thousands of items were rebuilt with every change. The pop-up builds its items only as it opens | `LazyPullDown`, `GroupQuickSwitchMenu` |
| `ConnectionsTable`: `NSTableView` instead of a SwiftUI `Table` | Measuring hosted cells made each step of a split view's animation stutter. The AppKit table keeps native multi-selection, context actions, keyboard commands and stable row IDs | `ConnectionsTable` |
| `StraySidebarItems` removes sidebar commands the system adds on its own | SwiftUI puts a hidden "Hide Sidebar" (⌥⌘S) in the Help menu, which still answers its shortcut and collapses the split view without `SidebarAnimator`, out of step with View → Hide Sidebar. SwiftUI offers no way to leave it out | `StraySidebarItems` |

## Acceptance

Major UI changes are reviewed from real rendered output. Reading source alone cannot establish
visual compliance, and a screenshot cannot establish keyboard or VoiceOver behavior.
