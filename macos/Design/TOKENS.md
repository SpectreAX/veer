# Design tokens

Defined in [Sources/VeerUI/Tokens.swift](../Sources/VeerUI/Tokens.swift), which is the source of
truth. Prefer a system semantic value; use a token when Veer needs its own.

## Spacing

`Spacing`, on a 4-point grid: `xxs` 2, `xs` 4, `sm` 8, `md` 12, `lg` 16, `xl` 24, `xxl` 32, `xxxl` 48.
Do not force native controls into matching sizes.

## Radius

`Radius`: `tiny` 4 (small marks: keycaps, map legend swatches), `small` 6, `medium` 10, `large` 16,
`xlarge` 20 (the Agent composer's glass), `xxlarge` 24 (`floatingPanel()`).

- Page code uses a token as it is: no literal radius and no arithmetic on `Radius`. A new size goes
  into `Radius` with a comment saying what it is for. The `no_literal_radius` lint rule checks this in
  `VeerApp` and `VeerUI`.
- Corners are continuous, the system's own. SwiftUI's `RoundedRectangle(cornerRadius:)` already
  defaults to `style: .continuous` (the SDK declares it so), so writing the style out changes nothing;
  never use `.circular`.

## Layout

`Metrics`: `iconTarget` 28 (an icon-only button's click target, via `.labelStyle(.iconTarget)`, which puts the frame inside the label), `readingWidth` 760, `sidebarWidth` 240, `inspectorWidth` 360, `minWindow` 860 × 560,
`defaultWindow` 1080 × 720, `compactBreakpoint` 1100, `roomyTitleWidth` 960, `attachmentWidth` 220.

## Motion

`Motion.quick` (ease out, 0.15 s) and `Motion.standard` (ease in-out, 0.22 s). `Motion.panel` is the
Agent panel's spring (response 0.36, damping 0.9). The panel's work after the motion waits for the
spring's own completion, not a fixed time. `Motion.toolbar` is the top row's glass groups on a page
switch (spring 0.38 s, bounce 0.14). `Motion.ripple` (ease out, 0.6 s) and `Motion.step` (a 0.01 s step
that lands at once) are the Overview's ripple. With Reduce Motion on, only fade:
`Motion.unlessReduced(_:_:)` drops an animation that moves, resizes or scrolls. Page code uses these
tokens only (`no_literal_animation`).

## Color

| Token | Use |
|---|---|
| `veerAccent` | Small areas: primary actions, the node in use, written state |
| `accentFill` | Behind a label: primary actions and toolbar toggles that are on. Darker than `veerAccent` in dark |
| `onAccent` | A label or glyph on `accentFill` |
| `accentOnGlass` | Green text on Liquid Glass (a toast's Retry, Undo). Light uses the accent's Increase Contrast green, as glass lightens the accent to 3.9:1; dark keeps the accent |
| `selectionFill` | The selected row of a sidebar or list, with `onAccent` over it |
| `userBubble` | The user's message bubble |
| `statusSuccess`, `statusWarning`, `statusFailure`, `statusInfo` | Status, always with an icon and text through `StatusKind`. Warning and failure are darker than the system's in light, as small text on white |
| `surface`, `surfaceRaised`, `surfaceSunken` | Window, raised and recessed backgrounds |
| `separatorLine` | Separators |
| `codeBackground` | Code and diffs |
| `diffAdded`, `diffRemoved` | Diff lines |
| `subtleFill` | Quiet fill for secondary text |
| `ChartPalette` | Categorical chart colors in fixed order. A seventh category folds into `other` |

Every custom color covers light, dark and their Increase Contrast variants (`adaptive(...)` in
`Tokens.swift`), or comes from a system color that does. `ChartPalette` is the exception: it keeps its
color-blindness-checked pairs under Increase Contrast too (light or dark by appearance) and relies on
legends that show each value.

Use `Color.primary` and `Color.secondary` for text. Raw colors belong only in `VeerUI`; SwiftLint
enforces this.

## Typography

Semantic text styles: `.largeTitle`, `.title`, `.title2`, `.title3`, `.headline`, `.body`, `.callout`,
`.subheadline`, `.footnote`, `.caption`. Code and logs use `Typography.code` and `Typography.codeSmall`.

A fixed size needs a product reason in a comment. SwiftLint flags `.system(size:)`.

## Symbols

Prefer SF Symbols, choose them for meaning, and label icon-only controls. Status symbols come from
`StatusKind.symbol`.
