import Foundation
import Testing
import ColorEngine

/// A curated corpus of palettes with known quality, used to check that the
/// scorer ranks deliberately strong palettes above deliberately poor ones and
/// that each scoring term reacts in the documented direction.
enum ScoringCorpus {
    struct Fixture: Sendable, CustomTestStringConvertible {
        let name: String
        let hexes: [String]
        let style: StyleProfile
        var colors: [ColorValue] { palette(hexes) }
        var testDescription: String { name }
    }

    /// Well-known, balanced palettes across warm/cool, light/dark,
    /// neutral/vivid, monochrome ramps, complementary and multi-hue.
    static let strong: [Fixture] = [
        Fixture(name: "sunset multi-hue", hexes: ["#264653", "#2A9D8F", "#E9C46A", "#F4A261", "#E76F51"], style: .balanced),
        Fixture(name: "navy/red/amber", hexes: ["#003049", "#D62828", "#F77F00", "#FCBF49", "#EAE2B7"], style: .balanced),
        Fixture(name: "sky and orange complementary", hexes: ["#8ECAE6", "#219EBC", "#023047", "#FFB703", "#FB8500"], style: .balanced),
        Fixture(name: "olive earth", hexes: ["#606C38", "#283618", "#FEFAE0", "#DDA15E", "#BC6C25"], style: .earthy),
        Fixture(name: "nord cool", hexes: ["#2E3440", "#4C566A", "#D8DEE9", "#88C0D0", "#5E81AC"], style: .cool),
        Fixture(name: "blue monochrome ramp", hexes: ["#E3F2FD", "#90CAF9", "#42A5F5", "#1E88E5", "#0D47A1"], style: .balanced),
        Fixture(name: "teal/coral complementary", hexes: ["#0B3954", "#087E8B", "#BFD7EA", "#FF5A5F", "#C81D25"], style: .balanced),
        Fixture(name: "oxford dark ramp", hexes: ["#0D1B2A", "#1B263B", "#415A77", "#778DA9", "#E0E1DD"], style: .balanced),
        Fixture(name: "warm editorial", hexes: ["#F4F1DE", "#E07A5F", "#3D405B", "#81B29A", "#F2CC8F"], style: .balanced),
        Fixture(name: "vivid rainbow", hexes: ["#FF595E", "#FFCA3A", "#8AC926", "#1982C4", "#6A4C93"], style: .vivid),
        Fixture(name: "muted rose", hexes: ["#6D6875", "#B5838D", "#E5989B", "#FFB4A2", "#FFCDB2"], style: .muted),
        Fixture(name: "light airy", hexes: ["#F7F7F2", "#E4E6C3", "#A7C4BC", "#DFBBB1", "#88A0A8"], style: .light),
    ]

    /// Deliberately poor palettes, one failure shape each.
    static let poor: [Fixture] = [
        Fixture(name: "near-duplicates", hexes: ["#3A7BD5", "#3B7DD8", "#397AD3", "#E4572E", "#E5592F"], style: .balanced),
        Fixture(name: "five equally loud", hexes: ["#FF00FF", "#FF0000", "#0080FF", "#00C000", "#FF8000"], style: .balanced),
        Fixture(name: "muddy mid browns", hexes: ["#7D6B55", "#6F6450", "#8A7255", "#76705A", "#6B5D4D"], style: .balanced),
        Fixture(name: "unrelated outlier", hexes: ["#1D3557", "#457B9D", "#A8DADC", "#2A6F97", "#39FF14"], style: .balanced),
        Fixture(name: "accidental near-neutrals", hexes: ["#9A9490", "#8F969C", "#A39A92", "#949C94", "#7F8A8F"], style: .balanced),
        Fixture(name: "all the same lightness", hexes: ["#D87879", "#B39532", "#40AF84", "#40A3D8", "#AD83D1"], style: .balanced),
        Fixture(name: "garish primaries", hexes: ["#FF0000", "#00FF00", "#0000FF", "#FFFF00", "#FF00FF"], style: .balanced),
        Fixture(name: "gray duplicates plus red twins", hexes: ["#808080", "#828282", "#7E7E7E", "#FF0000", "#FE0202"], style: .balanced),
    ]

    /// Scores a palette the way analysis does: classify the hue structure,
    /// then score against that template under the fixture's style.
    static func score(_ colors: [ColorValue], style: StyleProfile = .balanced,
                      preferences: GenerationPreferences = .neutral) -> (terms: [ScoreTerm: TermScore], total: Double) {
        let classification = PaletteAnalyzer.classify(colors.map(\.oklch))
        let template = classification.method.flatMap { $0.templates(custom: CustomHarmony()).first }
            ?? HueTemplate(name: "Free", anchors: [0], jitter: 30)
        let scorer = PaletteScorer(context: PaletteScorer.context(for: style, preferences: preferences))
        return scorer.breakdown(colors, template: template, base: classification.baseHue)
    }

    static func score(_ fixture: Fixture) -> (terms: [ScoreTerm: TermScore], total: Double) {
        score(fixture.colors, style: fixture.style)
    }
}

@Suite("Scoring corpus")
struct ScoringCorpusTests {
    static let balanced = PaletteScorer(context: PaletteScorer.context(for: .balanced))
    static let analogous = HarmonyMethod.analogous.templates(custom: CustomHarmony())[0]

    @Test("Strong palettes outscore poor palettes by a clear margin")
    func strongBeatsPoor() {
        let strong = ScoringCorpus.strong.map { ($0.name, ScoringCorpus.score($0).total) }
        let poor = ScoringCorpus.poor.map { ($0.name, ScoringCorpus.score($0).total) }
        for (name, total) in strong + poor { print(String(format: "CORPUS %-32@ %.3f", name as NSString, total)) }
        let strongMean = Stats.mean(strong.map(\.1)), poorMean = Stats.mean(poor.map(\.1))
        print(String(format: "CORPUS mean strong %.3f vs poor %.3f", strongMean, poorMean))
        #expect(strongMean > poorMean + 0.08)
        // The median strong palette beats the best-but-one poor palette.
        let sortedPoor = poor.map(\.1).sorted(by: >)
        #expect(Stats.median(strong.map(\.1)) > sortedPoor[1])
        // Every strong palette beats the mean poor palette.
        for (name, total) in strong { #expect(total > poorMean, "\(name) scored \(total)") }
    }

    @Test("All fixtures produce finite scores in 0…1", arguments: ScoringCorpus.strong + ScoringCorpus.poor)
    func scoresBounded(_ fixture: ScoringCorpus.Fixture) {
        let (terms, total) = ScoringCorpus.score(fixture)
        #expect(total.isFinite && (0...1).contains(total))
        for (term, value) in terms {
            #expect((0...1).contains(value.score), "\(term) = \(value.score)")
            #expect(value.weight > 0)
        }
        let weighted = terms.values.reduce(0) { $0 + $1.score * $1.weight } / terms.values.reduce(0) { $0 + $1.weight }
        #expect(abs(weighted - total) < 1e-12)
    }

    @Test("breakdown agrees with total")
    func breakdownMatchesTotal() {
        for fixture in ScoringCorpus.strong {
            let template = Self.analogous
            let a = Self.balanced.total(fixture.colors, template: template, base: 200)
            let b = Self.balanced.breakdown(fixture.colors, template: template, base: 200).total
            #expect(abs(a - b) < 1e-12)
        }
    }

    // MARK: - Per-term direction tests

    static let base = palette(["#264653", "#2A9D8F", "#E9C46A", "#F4A261", "#E76F51"])

    func term(_ term: ScoreTerm, _ colors: [ColorValue], scorer: PaletteScorer = balanced,
              template: HueTemplate = analogous, base: Double = 200) -> Double {
        scorer.breakdown(colors, template: template, base: base).terms[term]?.score ?? .nan
    }

    @Test("duplicates and separation drop for a near-duplicate pair")
    func duplicatesTerm() {
        var dup = Self.base
        dup[4] = Self.base[0].withOKLCH(l: Self.base[0].oklch.l + 0.01)
        #expect(term(.duplicates, Self.base) == 1)
        #expect(term(.duplicates, dup) <= 0.5)
        #expect(term(.separation, dup) < term(.separation, Self.base))
        var twoDups = dup
        twoDups[3] = Self.base[1].withOKLCH(c: Self.base[1].oklch.c + 0.01)
        #expect(term(.duplicates, twoDups) < term(.duplicates, dup))
    }

    @Test("lightnessRhythm drops for same-lightness palettes")
    func lightnessRhythmTerm() {
        let hues = [20.0, 92, 164, 236, 308]
        let flat = hues.map { oklch(0.68, 0.12, $0) }
        let spread = hues.enumerated().map { oklch(0.35 + 0.13 * Double($0.offset), 0.12, $0.element) }
        let uneven = hues.enumerated().map { oklch([0.3, 0.33, 0.36, 0.39, 0.9][$0.offset], 0.12, $0.element) }
        #expect(term(.lightnessRhythm, flat) < 0.5)
        #expect(term(.lightnessRhythm, spread) > 0.9)
        #expect(term(.lightnessRhythm, uneven) < term(.lightnessRhythm, spread))
    }

    @Test("aesthetic drops for equally loud, muddy, accidental-neutral and outlier palettes")
    func aestheticTerm() {
        let calm = Self.base
        #expect(term(.aesthetic, calm) > 0.9)
        let loud = palette(["#FF00FF", "#FF0000", "#0080FF", "#00C000", "#FF8000"])
        #expect(term(.aesthetic, loud) <= 0.7)
        // The same hues with a hierarchy of chroma and lightness are not penalized as loud.
        let tamed = loud.enumerated().map { i, c in c.withOKLCH(l: [0.3, 0.5, 0.65, 0.8, 0.92][i], c: c.oklch.c * [0.4, 1, 0.5, 0.3, 0.2][i]) }
            .map { GamutMapper.strictlyReduceChroma($0, to: .sRGB) }
        #expect(term(.aesthetic, tamed) > term(.aesthetic, loud))

        let muddy = palette(["#7D6B55", "#6F6450", "#8A7255", "#76705A", "#6B5D4D"])
        #expect(term(.aesthetic, muddy) < term(.aesthetic, calm))

        let accidental = (0..<5).map { oklch(0.3 + 0.15 * Double($0), 0.032, 60 + 50 * Double($0)) }
        let trueGrays = (0..<5).map { oklch(0.3 + 0.15 * Double($0), 0.005, 60 + 50 * Double($0)) }
        #expect(term(.aesthetic, accidental) < term(.aesthetic, trueGrays))

        let family = [200.0, 225, 180, 210].enumerated().map { oklch(0.35 + 0.15 * Double($0.offset), 0.1, $0.element) }
        let withOutlier = family + [oklch(0.8, 0.2, 95)]
        let withFriend = family + [oklch(0.8, 0.1, 195)]
        #expect(term(.aesthetic, withOutlier, base: 200) < term(.aesthetic, withFriend, base: 200))
    }

    @Test("harmony drops when one hue leaves the template")
    func harmonyTerm() {
        let onTemplate = [200.0, 230, 170, 200, 230].enumerated().map { oklch(0.35 + 0.13 * Double($0.offset), 0.12, $0.element) }
        var offTemplate = onTemplate
        offTemplate[2] = oklch(0.61, 0.12, 20)
        let onScore = term(.harmony, onTemplate, base: 200)
        let offScore = term(.harmony, offTemplate, base: 200)
        #expect(onScore > 0.95)
        #expect(offScore < onScore - 0.1)
        // Rotating the template away from the hues also drops the fit.
        #expect(term(.harmony, onTemplate, base: 290) < onScore - 0.3)
        // All-neutral palettes get a fixed, middling harmony score.
        let grays = (0..<4).map { oklch(0.2 + 0.2 * Double($0), 0, 0) }
        #expect(abs(term(.harmony, grays) - 0.55) < 1e-12)
    }

    @Test("temperature follows the target")
    func temperatureTerm() {
        let warm = [30.0, 50, 70, 45].enumerated().map { oklch(0.4 + 0.15 * Double($0.offset), 0.13, $0.element) }
        let cool = [220.0, 240, 260, 235].enumerated().map { oklch(0.4 + 0.15 * Double($0.offset), 0.13, $0.element) }
        var warmPrefs = GenerationPreferences(); warmPrefs.temperature = 1
        var coolPrefs = GenerationPreferences(); coolPrefs.temperature = -1
        let warmScorer = PaletteScorer(context: PaletteScorer.context(for: .balanced, preferences: warmPrefs))
        let coolScorer = PaletteScorer(context: PaletteScorer.context(for: .balanced, preferences: coolPrefs))
        #expect(term(.temperature, warm, scorer: warmScorer) > 0.8)
        #expect(term(.temperature, cool, scorer: warmScorer) < 0.2)
        #expect(term(.temperature, cool, scorer: coolScorer) > term(.temperature, warm, scorer: coolScorer))
        // No preference and no profile target: the term does not apply.
        #expect(Self.balanced.breakdown(warm, template: Self.analogous, base: 40).terms[.temperature] == nil)
        // Profiles with a target apply it without a user preference.
        let warmProfile = PaletteScorer(context: PaletteScorer.context(for: .warm))
        #expect(term(.temperature, warm, scorer: warmProfile) > term(.temperature, cool, scorer: warmProfile))
    }

    @Test("chromaBalance and profileFit follow the style envelope")
    func envelopeTerms() {
        let mutedScorer = PaletteScorer(context: PaletteScorer.context(for: .muted))
        let pastelScorer = PaletteScorer(context: PaletteScorer.context(for: .pastel))
        let mutedPalette = palette(["#6D6875", "#B5838D", "#8E9AAF", "#CBC0D3", "#4A4E69"])
        let vividPalette = palette(["#FF595E", "#FFCA3A", "#8AC926", "#1982C4", "#6A4C93"])
        #expect(term(.chromaBalance, mutedPalette, scorer: mutedScorer) > term(.chromaBalance, vividPalette, scorer: mutedScorer))
        #expect(term(.profileFit, mutedPalette, scorer: mutedScorer) > term(.profileFit, vividPalette, scorer: mutedScorer))
        // Pastels as the profile defines them: L 0.82–0.95 at 28–70 % of the
        // in-gamut chroma (very pale tints like #FFEFCF exceed 100 % there).
        let pastelPalette = palette(["#C9F3BF", "#A2DE9B", "#F2C4DB", "#97D1D0", "#E2B4D3"])
        let darkPalette = palette(["#0D1B2A", "#3A0CA3", "#1B4332", "#4A1C1C", "#2B2D42"])
        let pastelFit = term(.profileFit, pastelPalette, scorer: pastelScorer)
        let darkFit = term(.profileFit, darkPalette, scorer: pastelScorer)
        #expect(pastelFit > 0.85)
        #expect(darkFit < 0.6)
        #expect(pastelFit - darkFit > 0.3)
    }

    @Test("gamutFragility penalizes wide-gamut edge colors in a P3 context")
    func gamutFragilityTerm() {
        let p3Scorer = PaletteScorer(context: PaletteScorer.context(for: .balanced, gamut: .displayP3))
        let edge = [RGB(r: 1, g: 0, b: 0), RGB(r: 0, g: 1, b: 0), RGB(r: 0, g: 0, b: 1), RGB(r: 1, g: 0, b: 1)]
            .map { ColorValue(rgb: $0, space: .displayP3) }
        let safe = palette(["#264653", "#2A9D8F", "#E9C46A", "#F4A261"])
        #expect(term(.gamutFragility, safe, scorer: p3Scorer) > 0.95)
        #expect(term(.gamutFragility, edge, scorer: p3Scorer) < 0.5)
    }

    @Test("novelty is low for a repeat of a recent palette and high for something new")
    func noveltyTerm() {
        var context = PaletteScorer.context(for: .balanced)
        context.recentPalettes = [Self.base.map(\.lab)]
        let scorer = PaletteScorer(context: context)
        #expect(term(.novelty, Self.base, scorer: scorer) == 0)
        let fresh = palette(["#0D1B2A", "#3A0CA3", "#F72585", "#4CC9F0", "#FFFFFF"])
        #expect(term(.novelty, fresh, scorer: scorer) == 1)
        let nudged = Self.base.map { $0.withOKLCH(l: $0.oklch.l + 0.04) }
        let n = term(.novelty, nudged, scorer: scorer)
        #expect(n > 0 && n < 1)
        // Without history the term does not apply.
        #expect(Self.balanced.breakdown(Self.base, template: Self.analogous, base: 200).terms[.novelty] == nil)
    }

    @Test("semantic term reflects role constraints")
    func semanticTerm() {
        var context = PaletteScorer.context(for: .balanced)
        context.semantic = SemanticPlan(roles: [.background, .text, .primary], theme: .light, style: .balanced,
                                        textThreshold: .aaNormal, locked: [:], anchorCount: 3)
        let scorer = PaletteScorer(context: context)
        let readable = [ColorValue.white, hex("#1A1A1A"), hex("#1E63C4")]
        let unreadable = [ColorValue.white, hex("#DDDDDD"), hex("#1E63C4")]
        #expect(term(.semantic, readable, scorer: scorer) == 1)
        #expect(term(.semantic, unreadable, scorer: scorer) < 0.9)
        // Semantic scoring drops the palette-shape terms.
        let terms = scorer.breakdown(readable, template: Self.analogous, base: 250).terms
        #expect(terms[.lightnessRhythm] == nil && terms[.aesthetic] == nil)
    }
}
