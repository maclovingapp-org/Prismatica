import Foundation
import Testing
import ColorEngine

@Suite("Palette description parser")
struct DescriptionParserTests {
    struct Expectation: Sendable, CustomTestStringConvertible {
        let text: String
        let concept: String
        let style: StyleProfile?
        let harmony: HarmonyMethod?
        let temperature: Double?
        var testDescription: String { text }
    }

    /// The documented concept table (PaletteDescriptionParser.concepts).
    static let documented: [Expectation] = [
        .init(text: "ocean", concept: "Ocean", style: .cool, harmony: .analogous, temperature: -0.7),
        .init(text: "autumn", concept: "Autumn", style: .warm, harmony: .analogous, temperature: 0.8),
        .init(text: "luxury", concept: "Luxury", style: .dark, harmony: .complementary, temperature: nil),
        .init(text: "playful", concept: "Playful", style: .vivid, harmony: .triadic, temperature: nil),
        .init(text: "calm", concept: "Calm", style: .muted, harmony: .analogous, temperature: nil),
        .init(text: "cyberpunk", concept: "Cyberpunk", style: .neon, harmony: .complementary, temperature: nil),
        .init(text: "editorial", concept: "Editorial", style: .muted, harmony: .complementary, temperature: nil),
        .init(text: "healthcare", concept: "Healthcare", style: .light, harmony: .analogous, temperature: -0.4),
        .init(text: "finance", concept: "Finance", style: .balanced, harmony: .complementary, temperature: -0.3),
    ]

    @Test("Theme and mood words map to their documented constraints", arguments: documented)
    func documentedConcepts(_ e: Expectation) {
        let intent = PaletteDescriptionParser.parse(e.text)
        #expect(intent.matchedConcepts == [e.concept])
        #expect(intent.style == e.style)
        #expect(intent.harmony == e.harmony)
        #expect(intent.temperature == e.temperature)
        #expect(!intent.seedColors.isEmpty)
        #expect(!intent.isEmpty)
        // Synonyms, plurals, capitals and punctuation reach the same concept.
        #expect(PaletteDescriptionParser.parse("  \(e.text.uppercased())!!! ").matchedConcepts == [e.concept])
    }

    @Test("Synonyms and plurals", arguments: [
        ("seaside waves", ["Beach", "Ocean"]), ("an elegant logo", ["Luxury"]), ("for kids", ["Playful"]),
        ("fintech app", ["Finance", "Tech"]), ("medical", ["Healthcare"]), ("synthwave", ["Cyberpunk"]),
        ("oceans", ["Ocean"]), ("forests", ["Forest"]),
    ])
    func synonyms(text: String, concepts: [String]) {
        #expect(Set(PaletteDescriptionParser.parse(text).matchedConcepts) == Set(concepts))
    }

    @Test("Negation suppresses a concept")
    func negation() {
        let notNeon = PaletteDescriptionParser.parse("not neon")
        #expect(notNeon.style == nil)
        #expect(notNeon.matchedConcepts == ["not neon"])
        let vividNotNeon = PaletteDescriptionParser.parse("vivid but not neon")
        #expect(vividNotNeon.style == .vivid)
        #expect(vividNotNeon.matchedConcepts.contains("not neon"))
        #expect(vividNotNeon.matchedConcepts.contains("Vivid"))
        for phrase in ["no neon", "without neon", "non neon"] {
            #expect(PaletteDescriptionParser.parse("calm \(phrase)").style == .muted, "\(phrase)")
        }
        // Negation only reaches the word right after the negator.
        #expect(PaletteDescriptionParser.parse("not dark but neon").style == .neon)
    }

    @Test("Multi-word keywords win over their single-word parts")
    func multiWord() {
        let split = PaletteDescriptionParser.parse("split complementary sunset")
        #expect(split.harmony == .splitComplementary)
        #expect(split.matchedConcepts.contains("Split complementary"))
        #expect(!split.matchedConcepts.contains("Complementary"))
        #expect(PaletteDescriptionParser.parse("golden hour").matchedConcepts == ["Sunset"])
        #expect(PaletteDescriptionParser.parse("dark mode").style == .dark)
        #expect(PaletteDescriptionParser.parse("light mode").style == .light)
        #expect(PaletteDescriptionParser.parse("bright white").matchedConcepts == ["Light"])
        #expect(PaletteDescriptionParser.parse("high contrast").contrast == 0.95)
        #expect(PaletteDescriptionParser.parse("low contrast").contrast == 0.2)
        #expect(PaletteDescriptionParser.parse("single hue").harmony == .monochromatic)
    }

    @Test("Combining concepts: first style wins, temperatures and chroma average, contrast takes the max")
    func combining() {
        // Adjacent keywords both match (regression: the shared space used to
        // make the second one look like an overlap and drop it).
        let intent = PaletteDescriptionParser.parse("autumn ocean")
        #expect(Set(intent.matchedConcepts) == ["Autumn", "Ocean"])
        // Longer keywords are matched first, so "autumn" sets the style…
        #expect(intent.style == .warm)
        // …while temperatures average: (0.8 + −0.7) / 2.
        #expect(intent.temperature.map { abs($0 - 0.05) < 1e-12 } == true)
        let calmOcean = PaletteDescriptionParser.parse("calm ocean")
        #expect(Set(calmOcean.matchedConcepts) == ["Calm", "Ocean"])
        #expect(calmOcean.chroma == -0.3 && calmOcean.contrast == 0.35)
        let luxuryEditorial = PaletteDescriptionParser.parse("luxury editorial")
        #expect(luxuryEditorial.contrast == 0.85)
        #expect(luxuryEditorial.chroma.map { abs($0 - -0.2) < 1e-12 } == true)
        #expect(PaletteDescriptionParser.parse("red orange yellow teal blue purple pink brown").seedColors.count == 6)
        // Seeds are valid sRGB colors.
        for c in PaletteDescriptionParser.parse("cyberpunk tropical fire").seedColors {
            #expect(c.isInGamut(.sRGB))
        }
    }

    @Test("UI words enable semantic mode; unknown words give an empty intent")
    func semanticAndEmpty() {
        let ui = PaletteDescriptionParser.parse("finance dashboard")
        #expect(ui.semantic == true)
        #expect(ui.matchedConcepts.contains("UI roles"))
        #expect(PaletteDescriptionParser.parse("calm").semantic == nil)
        let empty = PaletteDescriptionParser.parse("qwerty zxcv 1234")
        #expect(empty.isEmpty)
        #expect(empty.style == nil && empty.harmony == nil && empty.seedColors.isEmpty)
        #expect(PaletteDescriptionParser.parse("").isEmpty)
        // Keywords only match whole words.
        #expect(PaletteDescriptionParser.parse("oceanic seashell").isEmpty)
    }

    @Test("apply(to:) writes the intent into a request")
    func apply() {
        var request = GenerationRequest(size: 5, seed: 1)
        let intent = PaletteDescriptionParser.parse("calm ocean")
        intent.apply(to: &request)
        #expect(request.style == intent.style)
        #expect(request.harmony == intent.harmony)
        #expect(request.preferences.temperature == intent.temperature)
        #expect(request.preferences.chroma == intent.chroma)
        #expect(request.preferences.contrast == intent.contrast)
        #expect(request.seedColors == intent.seedColors)
        // An empty intent leaves the request's preferences alone.
        var untouched = GenerationRequest(size: 5, style: .neon, seed: 1)
        PaletteDescriptionParser.parse("").apply(to: &untouched)
        #expect(untouched.style == .neon && untouched.preferences == .neutral)
    }

    @Test("seed(for:) is stable, case- and whitespace-insensitive")
    func stableSeed() {
        #expect(PaletteDescriptionParser.seed(for: "ocean") == 0x2EE6_BF01_71B8_65D1)
        #expect(PaletteDescriptionParser.seed(for: "  Ocean\n") == PaletteDescriptionParser.seed(for: "ocean"))
        #expect(PaletteDescriptionParser.seed(for: "OCEAN") == StableHash.fnv1a("ocean"))
        #expect(PaletteDescriptionParser.seed(for: "ocean") != PaletteDescriptionParser.seed(for: "oceans"))
    }

    @Test("Parsed intents drive generation deterministically")
    func parsedGeneration() throws {
        let text = "calm ocean"
        var request = GenerationRequest(size: 5, seed: PaletteDescriptionParser.seed(for: text))
        PaletteDescriptionParser.parse(text).apply(to: &request)
        let a = try PaletteGenerator().generate(request)
        let b = try PaletteGenerator().generate(request)
        #expect(a.colors == b.colors)
        #expect(Temperature.paletteWarmth(a.colors.map(\.oklch)) < 0)
    }
}
