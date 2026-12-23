# Working on Prismatica

## Requirements

- macOS 26.1 or newer. Liquid Glass, the Foundation Models framework and toolbar overflow priorities require it.
- Xcode 26 or newer with the Swift 6.2+ toolchain. Developed with Xcode 27 / Swift 6.4 on macOS 27.
- Apple silicon Mac.

## Build, run, test

```bash
./script/build_and_run.sh            # release build → dist/Prismatica.app, then open it
./script/build_and_run.sh --verify   # …and confirm the process and a visible window
./script/build_and_run.sh --debug    # debug configuration
./script/build_and_run.sh --no-open  # build and stage only
./script/build_and_run.sh --install  # also install to /Applications and open it from there
swift test                           # all unit/integration tests (engine + core)
swift test -c release --filter BenchmarkTests   # performance benchmarks
```

The script does the following:
- Quits a running copy.
- Builds with SwiftPM.
- Stages a real `.app` bundle with its Info.plist, icon and `prismatica://` URL scheme.
- Signs the bundle with the Apple Development certificate of your team (`SIGN_IDENTITY` overrides it; ad hoc when it is missing) and registers it with Launch Services.

You never need to open Xcode.

Development helpers:
- `script/make_icon.swift` regenerates the app icon.
- `script/make_image_fixtures.swift` regenerates the extraction test images.

## Architecture

```
Sources/
  ColorEngine/       Pure color science + generation (Foundation only; see ENGINE.md)
    Math/ Color/     Matrices, ColorValue, conversions, gamut mapping
    Accessibility/   WCAG contrast, nearest-fix, CVD simulation, robustness
    Generation/      RNG, harmony templates, style envelopes, scorer, generator,
                     semantic roles, offline description parser
    Analysis/        Harmony classification, metrics, gradients, variations, naming
    Extraction/      Perceptual k-means++ palette extraction
  PrismaticaCore/    Models, SwiftData persistence, import/export, Image I/O sampling,
                     Core Graphics palette-sheet rendering (no SwiftUI)
  Prismatica/        The app
    App/             Scenes, menus/commands, app services
    Features/        Workspace, Generator, Inspector, Library, Images, Contrast,
                     Visualizer, Export, Settings, Onboarding
    DesignSystem/    Shared components, motion tokens
    Services/        Off-main-actor generation, extraction, export; on-device describe
    Support/         Keyboard monitor, pasteboard, color bridging, preferences
Tests/
  ColorEngineTests/  150 tests: conversions, gamut, contrast, CVD, RNG goldens, generator
                     properties, golden palettes, statistics over seeds, scoring corpus,
                     semantic constraints, extraction, parser, analysis, benchmarks
  PrismaticaCoreTests/ 89 tests (incl. 20-color export round trips): every import/export format, round trips, fixtures,
                     image-file extraction, SwiftData persistence
```

The window uses a floating Liquid Glass layout:
- System glass (`NSGlassEffectView`) forms the whole window background.
- The content card (the palette canvas and other workspaces) and the inspector float over it, separated by a fixed 10 pt gap.
- A floating bar at the top center of the toolbar switches workspaces (⌘1–⌘5).
- The toolbar spans the top, so the title always sits after the window controls.
- In windows narrower than 980 pt the inspector floats over the card as a solid panel, so swatch colors never tint its fields.

State is deliberately narrow:
- Each window owns a `WorkspaceModel` (`@Observable`): its palette, selection, generator settings, session history and undo registration. Windows are fully independent.
- The SwiftData library is shared through `AppServices`.
- Menu commands reach the key window's model through `@FocusedValue`.
- Generation, image analysis and export rendering run in `@concurrent` services off the main actor, and stale work is cancelled.
- Every palette edit is a single `UndoManager` step. Slider drags and name edits coalesce into one step.

Persistence is a versioned SwiftData schema (`LibrarySchemaV1` plus a migration plan):
- Swatches are stored as a versioned JSON payload; derived data is never stored.
- The model has no unique constraints and every attribute has a default, so optional CloudKit sync can be added later.
- The store is `~/Library/Application Support/Prismatica/Library.store`.

## Features

- **Generator**
  - Edge-to-edge columns, 2–20 colors (5 by default; change it in Settings › General). Drag the seams between columns to resize them; drag a column to reorder.
  - Hovering or focusing a column shows an action rail: lock, edit, copy, move, duplicate, remove, and + to add a color after it. The same actions are in context menus, the Palette menu and the inspector.
  - Nine harmony methods, including Smart and Custom, and ten style profiles.
  - Adjustments: temperature, chroma, contrast, diversity and lightness range.
  - Semantic roles with light/dark theme and an AA/AAA text target.
  - Optional Display P3.
  - Deterministic seeds you can copy and reproduce.
  - 120-entry session history; Zen mode; "Describe a palette".
- **Inspector**
  - Name and role; the native color picker; OKLCH sliders; numeric fields for HEX, RGB, HSL, HSB, OKLCH, OKLab and Display P3; alpha.
  - Measurements: lightness, chroma, hue, luminance, best text color, gamut status.
  - Original-vs-sRGB-mapped preview for wide-gamut colors.
  - Copy in every format; seven variation families; harmony suggestions; similar colors.
  - Palette metadata: tags, favorite, project, collection.
  - Deterministic analysis, a contrast matrix, and an OKLCH gradient with shorter/longer/increasing/decreasing hue paths.
- **Library**
  - Grid and list views; search by name, tag, hex, color name or role.
  - Filters: favorites, hue families, tag, project, collection, date. Sorting.
  - "Find similar" using perceptual Chamfer distance.
  - Duplicate, rename, move and favorite; delete with confirmation and ⌘Z undo.
  - Clearly labeled sample palettes. Settings › Restore Samples brings them back.
- **Images**
  - Drop an image, paste it, or open it (anything Image I/O decodes).
  - Markers show where each extracted color came from. Click to add a pinned sample; drag or delete markers.
  - 2–20 colors with live re-extraction. Pin, unpin or remove any extracted color right on its chip; click a candidate to pin it.
  - Tuning: background suppression, separation, chroma and contrast.
  - Saliency modes, transparency backdrop, progress and cancellation.
  - Use the result in the Generator or save it to the Library.
- **Contrast**
  - Pair preview at several sizes and weights, with AA, AAA, large-text and UI-component results.
  - Nearest perceptual fix for either color.
  - Full clickable matrix.
  - Protanopia, deuteranopia, tritanopia and achromatopsia simulation with adjustable severity.
  - Robustness score and a list of confused pairs.
- **Visualizer**
  - Six real SwiftUI templates: dashboard, marketing page, editorial article, data chart, mobile card and token specimen.
  - Light and dark contexts, a role mapping editor and swap actions.
  - Charts use symbols, dash patterns, fill patterns and direct labels, never hue alone.
- **Export**
  - Live preview for every format.
  - Options: names, values, accessibility summary, value labels, token prefix, sRGB or Display P3, orientation, size and scale.
  - Copy, native Share, or Save with `NSSavePanel`.

## Import and export formats

| Format | Import | Export |
|---|---|---|
| Coolors-style link / dash-separated hex (`coolors.co/…`, `264653-2a9d8f`) | ✓ | — |
| `prismatica://palette/…` link | ✓ (also opens the app) | ✓ |
| HEX / RGB / HSL / OKLCH text lists, any text containing CSS colors | ✓ | ✓ |
| CSS custom properties | ✓ | ✓ |
| CSS utility classes, CSS `oklch()` with sRGB fallbacks | — | ✓ |
| JSON design tokens (Prismatica, W3C-style `$value`, arrays, name → color maps) | ✓ | ✓ |
| Swift `Color` / `NSColor` | — | ✓ |
| Tailwind config (v3 JS + v4 `@theme` comment) | — | ✓ |
| SVG swatch strip | — | ✓ |
| PNG and PDF palette sheets (optional accessibility summary) | — | ✓ |
| GIMP Palette (`.gpl`) | ✓ | ✓ |
| Adobe Swatch Exchange (`.ase`: RGB, Gray, LAB, CMYK) | ✓ | ✓ (RGB) |

Exports keep your swatch order, and each one states whether its values are sRGB or Display P3. Invalid files produce specific errors, for example "Line 7 of the GIMP palette has 2 numbers; expected R G B."

## Keyboard shortcuts

| Keys | Action |
|---|---|
| Space · ⌘↩ | Generate |
| L · ⌘L | Lock / unlock selected color |
| ← → · ⌥← ⌥→ (⌥⌘← ⌥⌘→ in menus) | Select · move color |
| Return | Edit selected color |
| Delete · ⌘⌫ | Remove color |
| ⌘C · ⇧⌘V | Copy color · paste color |
| ⌘= · ⌘D | Add color · duplicate color |
| ⌥⌘] · ⌥⌘[ | More / fewer colors |
| ⌘S · ⇧⌘S | Save · save as new |
| ⌘E · ⇧⌘I · ⌘O | Export · import · open image |
| ⌘Z · ⇧⌘Z | Undo · redo |
| ⌘1–⌘5 | Generator, Library, Images, Contrast, Visualizer |
| ⌃⌘I | Toggle inspector |
| ⇧⌘F · Esc | Zen mode · exit |
| ⌘N · ⇧⌘N · ⌘, · ⌘/ | New window · new palette · Settings · shortcut list |

Space and the single-letter keys never fire while a text field, slider, button or other control has focus. The rule is enforced per window by a local event monitor that checks the first responder.

## The color engine in brief

Generation is a seeded, deterministic, constrained optimization in OKLCH:

1. Harmony templates give hue priors. When colors are locked, the template is fitted to all of them for a best compromise.
2. Lightness and chroma are sampled from style envelopes as fractions of the real gamut limit.
3. A quasi-random candidate pool is scored on eleven documented terms, then the best candidates are refined by simulated annealing.
4. Semantic mode adds a contrast and color-vision constraint graph. Anything left unmet is reported, not hidden.

A 5-color palette takes about 2 ms in release builds, and a 20-color palette about 15 ms. Details, sources and measured numbers are in **ENGINE.md**.

## Privacy

Prismatica has:
- no networking code of its own; the only network request is Sparkle’s update check to macloving.app
- no analytics or telemetry, and no third-party SDKs besides MaclovingKit and Sparkle
- no accounts, and no secrets or API keys

Palettes, images and settings stay on your Mac.

"Describe a palette" uses Apple's on-device language model when it's available and you allow it in Settings. Nothing is sent off the Mac, and an offline keyword map always runs as well.

Development logging uses the unified logging system and never records palette contents publicly.

## Known limitations

- **Accessibility settings.** Reduce Motion (animations become instant), Reduce Transparency and Increase Contrast rely on system behavior. Glass and system controls adapt automatically. They were checked in code, not by toggling the settings on the development Mac.
- **UI automation.** There are no XCUITest UI tests, because a Swift package can't host a UI-test target. Local QA drove the real app through a DEBUG-only automation hook (`Support/QAAutomation.swift`, compiled out of release builds) and an accessibility-tree audit.
- **ASE and share links.** Both store sRGB only, and GPL, ASE and share links don't carry roles. CMYK in ASE uses a simple conversion without a color profile.
- **Very narrow windows.** The inspector floats over part of the canvas; hide it with ⌃⌘I.
- **Signing.** The app is signed with the team's Apple Development certificate for local use only. It is not notarized.
