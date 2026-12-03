# Design rationale

The measurements, comparisons and abandoned approaches behind rules in
[DESIGN_SPEC.md](../../DESIGN_SPEC.md). The rules themselves live there; this file says how they were
reached, so a later change can check whether a reason still holds. Moved here from DESIGN_SPEC on
2026-12-03 without changing any conclusion.

## Materials

### Separator lines at a bar

macOS draws a separator line across a bar's full width, whatever the scroll edge style, unless glass
reaches close to the bar's edges. Seen under a plain header, under a suggestion card on its own, at a
bar with something drawn past its bounds, and where the composer stops well short of the sides:
12 pt margins are close enough; 24 pt, or a 760 pt reading width in a wide window, are not. This was
measured, not documented, and `scrollEdgeEffectHidden` does not remove it.

That is why the panel's bars are glass edge to edge, why the button back to the newest turn floats
over the conversation rather than sitting in the composer's bar, and why the Agent page, whose
composer stops at the reading width, keeps a plain inset over a fade of the page's own color (its
background, so the fade has no edge).

### The composer's rim and shadow (decided 2026-11-17)

In an active window the system draws a 1-pixel rim along the composer glass's top edge and a shadow
that falls only downward (about 15 pt), none above. A standalone app with one glass shape and no Veer
code draws the same, and the API has no control over either. Regular glass, clear glass, and regular
glass with an all-round app shadow were compared; Veer adds no shadow of its own.

### Ghost text behind regular glass

In an active window regular glass shows sharp content behind it as readable ghost text, and the API
has no blur control. `SoftenedUnderComposer` therefore blurs and fades the conversation's lines and
cards in proportion to how much of each is under the composer. It follows layout rather than drawing:
a draw-time `visualEffect` on every line kept a layer each, about 47 MB. It goes on each line directly,
as a container wrapping each child slowed the panel's motion.

### Active and inactive windows (decided 2026-11-17)

Liquid Glass shows a soft shadow and a firmer rim while Veer is the active app, and is flatter with no
shadow when it is not. The API has no control over this. The panel keeps the system's behaviour rather
than imitating either state. A background capture therefore shows the inactive look, not the target.

### Composer controls (2026-11-22)

The composer's option controls used `ToggleChip` and `PillButtonStyle` before they became system
buttons (`composerOption()`). Web search's on state fills with `accentFill`, as the toolbar's toggles
do, not the system accent, which is blue by default.

## The page title capsule

Veer draws its title itself, over the window rather than in the system toolbar it leaves empty, so the
system gives it no backing. Text scrolling under the row showed through the title, and the soft scroll
edge (`scrollEdgeEffectStyle(.soft)`) removes only about half its contrast and has no strength to set.
Tried and dropped:

- A full-width fade in the page background hid that text but also covered the colour of everything
  passing under the row.
- A variable-blur shader cost about 125–170 MB more memory.

The capsule is the same regular glass and 40 pt height as the toolbar's capsules. Bold text passing
right behind it still shows faintly through the glass, and text in the row outside the capsules has
only the soft edge.

## PanelRevealStack: the Agent panel's motion

- SwiftUI's inspector could crash on rapid reversal (`NSSplitViewController` throws if it changes
  mid-animation, crash on 2026-10-30).
- An AppKit-driven divider and a window that grows were each tried and felt wrong: per-frame window
  growth hitched on nearly every frame; an instant resize jumped.
- One animated value drives the page's width, as Codex for macOS does, and a spring reverses smoothly
  mid-motion.
- Revealing a panel resting in place read as a wipe, not a panel arriving, so the panel is pushed in
  from past the window's trailing edge as one piece at its full width.
- Placed by the layout at every frame, a long conversation's views were each given a new position, at
  about twice the dropped frames. The panel is laid out once where it rests and carried by a transform
  on the same animated value.
- Carried into the page, the spring made shapes interpolate on their own and drift from their text, so
  the page lays itself out from its real width at every frame instead.
- Switching the pointer off, choosing each grid's and row's arrangement, and building structure in the
  motion's first frame froze it for up to 200 ms, after which it resumed most of the way open. They
  now happen in the turn before the motion starts; input and focus follow after it ends.
- Responsive arrangements held at the narrow end's arrangement and switched at rest, as first tried,
  jumped before an open and after a close. They now blend with the width (`ArrangementBlend`).
- Beneath the opaque page, the panel's Liquid Glass shadow was cut off at the page edge and read as a
  vertical line left of the panel. A closed panel stays beneath, or its shadow would show at the
  window's trailing edge.

Further history is in `2026-11-11-panel-restructure.md` and `2026-11-13-panel-motion.md` beside this file.
