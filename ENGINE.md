# Prismatica color engine

`Sources/ColorEngine` is a Foundation-only module (no SwiftUI, no persistence) that owns all color science and palette generation. Everything here is deterministic and covered by `Tests/ColorEngineTests`.

## Color representation

`ColorValue` stores **OKLab (D65) + straight alpha + the RGB space it was authored in**. OKLab is unbounded, so one value can hold sRGB, Display P3 or anything wider without clipping; every other form is derived on demand:

| Form | Where | Notes |
|---|---|---|
| sRGB / Display P3 (encoded and linear) | `ColorValue.rgb(in:)`, `linearRGB(in:)` | sRGB transfer curve, sign-preserving for extended values |
| XYZ D65 | `ColorValue.xyz` | CSS Color 4 matrices |
| OKLab / OKLCH | `lab`, `oklch` | hue is reported as 0 (“powerless”) below chroma 0.0004 |
| HSL / HSV | `hsl`, `hsv` | computed from gamut-mapped sRGB |
| HEX | `hex`, `hexWithAlpha` | from gamut-mapped sRGB, 8-bit |
| CIE Lab D50 | `ColorSpaces.cieLab(from:)` | Bradford adaptation; used by ASE files |

All matrices are copied from CSS Color 4 § 18 (<https://www.w3.org/TR/css-color-4/#color-conversion-code>) and live in `ColorMath` so their provenance is auditable.

Which space is used for what:

- **OKLCH** is used for generation and for every human-facing adjustment (sliders, variations, contrast fixes), because its lightness and chroma track perception.
- **OKLab distance (ΔEOK)** is used for similarity, separation, duplicate detection and palette-to-palette distance. A just-noticeable difference is about 0.02.
- **Linear RGB** is used for alpha compositing, WCAG relative luminance and color-vision simulation.

**Near-neutral hues.** Below chroma 0.03 a color's hue is treated as unreliable:
- The generator ignores it for harmony.
- Gradients borrow the other endpoint's hue.
- The inspector's OKLCH sliders remember the last chosen hue, so raising chroma on a gray doesn't jump to red.

## Gamut mapping

`GamutMapper.map` implements the CSS Color 4 **binary-search gamut mapping with local MINDE** (<https://www.w3.org/TR/css-color-4/#binsearch>):
- It holds OKLCH L and h fixed and reduces chroma until the clipped result is within ΔEOK 0.02 of the unclipped color.
- This avoids the hue shifts of channel clamping; a test demonstrates mapping beats clamping on P3→sRGB hue error.
- Background: Björn Ottosson, "sRGB gamut clipping" (<https://bottosson.github.io/posts/gamutclipping/>).

`GamutMapper.strictlyReduceChroma` never clips at all; the generator uses it to guarantee in-gamut output.

`GamutBoundary` precomputes the maximum in-gamut chroma on a 101 (L) × 180 (h) grid per space (built once in about 20 ms, warmed at launch):
- Chroma is always sampled as a **fraction of that limit**, so "70 % chroma" means the same intensity for yellow and blue.
- `cuspLightness(h:)` gives the lightness at which a hue peaks. Vivid and neon styles pull toward it, so yellows stay yellow instead of turning olive.

Generated palettes are sRGB-safe by default. Display P3 exploration is opt-in (Adjust › Allow Display P3). Exports state which space their values are in.

## Contrast and color vision

- **WCAG 2.2** relative luminance (0.04045 threshold) on gamut-mapped sRGB; alpha is composited in linear light first. Thresholds: 3:1 (large text / UI components), 4.5:1 (AA text), 7:1 (AAA text). The UI always says passing contrast is not the whole of accessibility.
- **Nearest compliant fix** (`Contrast.nearestCompliant`) bisects OKLCH lightness in both directions, keeping hue (and chroma where the gamut allows), and returns the option with the smallest ΔEOK.
- **Color-vision simulation** uses Machado, Oliveira & Fernandes (2009) severity-1.0 matrices in linear sRGB for protanopia, deuteranopia and tritanopia, and luminance for achromatopsia. Partial severity interpolates from identity. All simulations are labeled approximations.
- **Robustness score** (0–100) penalizes pairs that are distinct in typical vision (ΔEOK ≥ 0.06) but fall below 0.06 under a simulation, weighted by pair importance.

## Deterministic generation

`PaletteGenerator.generate(_:)` is a pure function of `GenerationRequest`:
- size, locks by position, seed colors, harmony method and custom anchors
- style profile, preferences (temperature, chroma, lightness range, contrast, diversity)
- gamut, optional semantic roles, theme and text-contrast target
- recent palettes, and a `UInt64` seed

Randomness comes only from `SeededGenerator` (xoshiro256** seeded with SplitMix64) and an R_d quasi-random sequence (Roberts 2018), both integer-exact. Golden tests pin their first outputs and 12 complete palettes. Dictionary iteration is always sorted, so results are identical across launches.

Pipeline:

1. **Hue templates.** Each harmony maps to anchor offsets with a jitter prior (e.g. triadic `[0,120,240]` ± 10°). Smart mode draws from several templates, weighted by style. The angles are priors, not laws.
2. **Locks and seeds.** `TemplateFitter` rotates each template to minimize the chroma-weighted squared anchor distance of all locked and seed hues. With several locks this finds a best compromise instead of honoring only the first, and templates that fit the locks are preferred.
3. **Base hue region.** One region is drawn per request from the seeded RNG, respecting style hue bias and temperature. Candidates explore ±28° around it, which keeps hue coverage uniform across seeds (a statistical test guards this).
4. **Candidate pool** (140 + 24 × size, capped at 420). Each candidate draws its template, base hue offset and lightness placement from the quasi-random sequence:
   - Lightness is spread to the contrast/drama target inside the style envelope.
   - Values nearest the locked lightnesses are removed, so free swatches complement the locks.
   - Chroma is sampled as a fraction of the gamut limit.
   - An optional tinted-neutral slot and deep anchor slot are added per style.
   - Locked colors are injected bit-for-bit.
5. **Scoring** (`PaletteScorer`) — each term is 0–1; the total is their weighted mean. Weights and every threshold live in `EngineConfiguration`.

   | Term | Weight | Measures |
   |---|---|---|
   | harmony | 1.0 | Gaussian fit of chromatic hues to anchors + anchor coverage |
   | separation | 1.4 | minimum and mean nearest-neighbour ΔEOK vs. a size-dependent target |
   | lightnessRhythm | 1.2 | spread vs. the contrast target and evenness of steps |
   | chromaBalance | 0.8 | mean chroma fraction vs. the style, plus variety |
   | temperature | 0.6 | chroma-weighted warmth vs. the target (only when set) |
   | profileFit | 0.8 | share inside the style's L/C/hue envelope |
   | duplicates | 2.0 | pairs under ΔEOK 0.04 (0.028 for tonal ramps) |
   | gamutFragility | 0.4 | edge-of-gamut colors; destructive P3→sRGB mapping |
   | novelty | 0.8 | distance from the last 8 palettes this session |
   | aesthetic | 1.0 | equally loud colors, muddy mid-tones, accidental grays, one unrelated outlier |
   | semantic | 3.0 | role constraints (semantic mode only) |

6. **Refinement.** The best five distinct candidates run bounded simulated annealing: 50 + 10 × size single-gene mutations in L, chroma fraction or hue, with linearly decaying temperature and a separate seeded stream per chain.
7. **Result.** Output is checked finite and in gamut, with locks re-asserted. `GenerationDiagnostics` carries the seed, template, base hue, per-term scores, work counts, timing and constraint outcomes. The app shows it under Adjust › Why this palette.

**Style profiles** (`EngineConfiguration.envelope(for:)`) set real constraints:
- lightness and chroma-fraction envelopes, absolute chroma caps, hue bias
- neutral and dark-anchor slot probabilities, loudness tolerance, temperature target, mud tolerance, cusp attraction

**Palette size** (2–20, default 5) also shapes the envelope. Above eight swatches:
- lightness widens by 0.01 per extra swatch on each side (still inside the user's range)
- the chroma band and cap loosen
- hue jitter grows 7 % per extra swatch

This lets narrow styles such as pastel hold 20 distinguishable colors. In semantic mode, positions beyond the twelve distinct roles become variants (a second secondary, accent, status or surface color).

**Preferences** shift the envelope:
- chroma ±0.25 in fraction
- lightness range intersected with the style
- contrast → target lightness spread 0.22–0.80
- diversity scales hue jitter

### Role-aware generation

When semantic roles are on, `SemanticPlan` gives each role its own envelope. Light and dark themes differ:
- background, surface, border, text and muted text are low-chroma, tinted with the base hue
- primary, secondary and accent follow template anchors
- success, warning, destructive and info keep conventional hue ranges

It then builds a constraint graph:
- Text reaches the chosen threshold on background and surface; muted text reaches AA.
- Every chromatic role reaches 3:1 on the background.
- A readable label color exists for the primary role.
- Surface sits ΔL 0.015–0.09 off the background.
- Primary, secondary and accent stay ΔEOK ≥ 0.1 apart and ≥ 0.06 apart under protan, deutan and tritan simulation.
- Success and destructive stay distinct, and status hues stay in range.

After optimization, failing contrast constraints are repaired with the nearest-lightness fix (the background is adjusted if the text is locked). Anything still unmet is reported in `diagnostics.unsatisfiedConstraints`; the app lists it rather than claiming success.

## Image extraction

`ImageSampler` (PrismaticaCore) handles decoding:
- Decodes with Image I/O's thumbnail API, which applies EXIF orientation and subsamples huge files during decode.
- Draws into a Display P3 context, so embedded ICC profiles are honored and wide gamut is kept.
- Skips fully transparent pixels and composites partial alpha over a user-chosen backdrop in linear light.
- Emits ~37k OKLab samples from a 192-px analysis image.
- Samples are weighted by a deterministic local-contrast + rarity saliency map, or optionally Vision's attention saliency.

`ColorExtractor` (engine) handles clustering and selection:
1. Bins samples on a fine OKLab grid.
2. Runs seeded weighted k-means++ with 3× over-clustering (16–64 clusters).
3. Merges clusters closer than ΔEOK 0.035 and drops sub-0.4 % noise (strong accents are kept).
4. Represents each cluster by its medoid bin, a color that actually occurs in the image.
5. Greedily selects colors by damped population (share^γ, plus a large-region penalty) × chroma salience × hue-family novelty × a neutral-crowding penalty × separation. A big background or a sky gradient can't crowd out small accents.

Flat or monochrome images fill any remaining slots (up to 20) with evenly spaced stops between the extremes. Fixture tests cover photos, illustrations, UI screenshots, transparency, monochrome, dominant backgrounds and a 6000 × 4000 JPEG.

## Offline "Describe a palette"

`PaletteDescriptionParser.concepts` is a documented table: about 60 concepts (ocean, autumn, luxury, playful, calm, cyberpunk, editorial, healthcare, finance, …) mapped to style, harmony, temperature, chroma, contrast and OKLCH seed colors. It supports negation and multi-word keywords. The seed is a stable FNV-1a hash of the text.

When Apple's on-device model is available and enabled, the app also asks `SystemLanguageModel.default` for the same fields through guided generation:
- Keyword matches win; the model only fills gaps.
- No server model is ever used.

## Measured performance (release, Apple M5 Pro)

| Operation | Median | p95 |
|---|---|---|
| 5-color palette | 1.88 ms | 1.96 ms |
| 12-color palette | 6.88 ms | 7.21 ms |
| 20-color palette | 14.9 ms | 15.8 ms |
| 8-role semantic palette | 20.7 ms | 21.2 ms |
| 5-color with locks | 1.95 ms | 2.13 ms |
| Cluster 40k samples | 0.78 ms | 0.86 ms |
| Decode + extract 6000×4000 JPEG | 74 ms | — |

Generation runs off the main actor via `@concurrent` services and stops early on cancellation.
