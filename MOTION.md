# Prismatica motion

How animation works in the app, and the audit behind it (2026-11-21).

## Rules

- **One place for timing.** Every authored animation uses a token from `Sources/Prismatica/DesignSystem/Motion.swift`:
  `hover` 0.16 s, `press` 0.2 s, `selection` 0.3 s, `content` 0.32 s, `panel` 0.38 s, `reorder` 0.3 s, `glass` 0.3 s.
  Never write `.spring(...)`, `.easeInOut`, or a bare `withAnimation {}` in a feature file.
- **Bounce is earned by momentum.** Clicks, hovers and toggles are critically damped (`.smooth`). Only `reorder`
  (columns sliding aside during a drag) uses `.snappy`'s small overshoot.
- **Direct manipulation tracks 1:1.** Seam resizing, marker dragging, slider and field edits run with no animation.
  One-shot edits (apply a suggestion, fix contrast, drop, paste) ease with `content`.
- **Glass never fades.** No `.opacity(<1)` on a glass view or its ancestors, and no opacity transitions on glass.
  Glass that appears and disappears lives in a persistent `GlassEffectContainer` and uses
  `.glassEffectTransition(.materialize)` (toast, Zen controls, Images error capsule and progress badge). The docked
  glass inspector slides in from beyond the window edge at full material.
- **One animation source per property**, attached outside any conditional (`.animation(_:value:)` on a view that
  survives, or `withAnimation` at the mutation site, not both with different tokens).
- **Reduce Motion substitutes, never removes.** Every token becomes `.easeOut(duration: 0.15)`; slides become
  cross-fades (`Motion.transition(_:reduceMotion:)`); the switcher highlight cross-fades in place instead of gliding;
  the press scale is dropped (the press dim stays). System presentations (sheets, popovers, menus, toolbar glass) and
  symbol transitions adapt on their own.
- **Shadows come from shapes, not content.** Large surfaces (content card, floating inspector, Visualizer template)
  cast their shadow from a plain backing shape so animating content doesn't force an offscreen shadow pass.
- **Selection responds on click.** Single-click selection never waits for the double-click interval; double-click
  actions are a `simultaneousGesture`.

## Audit (before this pass)

1. Tokens: `standard` (.smooth 0.3), `quick` (.snappy 0.18) and `reorder` (hand-tuned spring 0.32/0.86) without
   named roles; hover used a bouncy preset; Reduce Motion returned `nil` (no feedback at all, and `.move` transitions
   still popped).
2. The drag-reorder spring never ran: `moveSwatch` → `perform` wrapped its own `withAnimation(standard)` inside the
   drop delegate's `withAnimation(reorder)`, and the inner one wins.
3. Glass faded: the toast, Zen controls and the docked inspector used `.opacity` transitions, and Zen controls sat
   under a permanent `.opacity(0.8)` (flattens the material). The Images error capsule and progress badge popped in.
4. The toast appeared unanimated (only its removal animated).
5. Workspace switcher: selection highlight jumped between items, hover was instant.
6. Swatch action rail and selection bar popped when selection changed by keyboard (only hover was animated); rail
   buttons had no hover easing and no press feedback.
7. Column seam: grip popped in; `NSCursor.push/pop` could unbalance when a drag ended outside the seam; the grip
   vanished mid-drag when the pointer outran the 10 pt seam; double-click reset jumped.
8. Single-click selection on swatch columns and library cards waited for the double-click timeout (a `count: 2` tap
   declared before the single tap).
9. Lock/unlock, apply-suggestion, fix-contrast and dropped colors changed instantly while other palette edits eased.
10. Library card hover/selection, Images chips, markers and drop-zone highlight changed instantly.
11. Content-derived shadows on the content card, floating inspector and Visualizer template (offscreen passes on
    every animation frame).

Popovers, sheets, menus, segmented pickers and toolbar glass are system presentations and were left as they are.
Onboarding still fades its glass buttons with its overlay; it is due to be rebuilt on `MaclovingOnboarding`.

## Tests

`Tests/PrismaticaAppTests`: token rules (damping, duration range, Reduce Motion substitution, press scale), rapid and
interrupted interactions (drag sweep reorder, rapid lock toggles, toast retargeting, coalesced slider edits, 15
rapid generates, rapid inspector/Zen toggles) and offscreen `ImageRenderer` snapshots of the canvas, card and switcher
in light and dark. Set `PRISMATICA_SNAPSHOT_DIR` to keep the PNGs. Liquid Glass is composited by the window server and
does not appear in `ImageRenderer` output, so glass motion still needs an on-screen look.
