import Foundation

/// Structured constraints derived from a natural-language palette description.
public struct PaletteIntent: Codable, Hashable, Sendable {
    public var style: StyleProfile?
    public var harmony: HarmonyMethod?
    public var temperature: Double?
    public var chroma: Double?
    public var contrast: Double?
    public var lightnessRange: ClosedRange<Double>?
    /// Inspiration colors (OKLCH) that steer base hue and chroma.
    public var seedColors: [ColorValue]
    public var semantic: Bool?
    /// Human-readable list of what was understood, for the UI.
    public var matchedConcepts: [String]

    public init(style: StyleProfile? = nil, harmony: HarmonyMethod? = nil, temperature: Double? = nil,
                chroma: Double? = nil, contrast: Double? = nil, lightnessRange: ClosedRange<Double>? = nil,
                seedColors: [ColorValue] = [], semantic: Bool? = nil, matchedConcepts: [String] = []) {
        self.style = style
        self.harmony = harmony
        self.temperature = temperature
        self.chroma = chroma
        self.contrast = contrast
        self.lightnessRange = lightnessRange
        self.seedColors = seedColors
        self.semantic = semantic
        self.matchedConcepts = matchedConcepts
    }

    public var isEmpty: Bool { matchedConcepts.isEmpty }

    /// Applies the intent on top of an existing request.
    public func apply(to request: inout GenerationRequest) {
        if let style { request.style = style }
        if let harmony { request.harmony = harmony }
        if let temperature { request.preferences.temperature = temperature }
        if let chroma { request.preferences.chroma = chroma }
        if let contrast { request.preferences.contrast = contrast }
        if let lightnessRange { request.preferences.lightnessRange = lightnessRange }
        request.seedColors = seedColors
    }
}

/// Deterministic, offline interpretation of palette descriptions.
///
/// Each concept maps to documented engine constraints (style profile,
/// harmony, temperature/chroma/contrast tendencies and OKLCH seed colors). The
/// table is the documentation: see `PaletteDescriptionParser.concepts`.
public enum PaletteDescriptionParser {
    public struct Concept: Sendable {
        public let name: String
        public let keywords: [String]
        public let style: StyleProfile?
        public let harmony: HarmonyMethod?
        public let temperature: Double?
        public let chroma: Double?
        public let contrast: Double?
        public let lightness: ClosedRange<Double>?
        /// (L, C, h) seeds.
        public let seeds: [(Double, Double, Double)]

        init(_ name: String, _ keywords: [String], style: StyleProfile? = nil, harmony: HarmonyMethod? = nil,
             temperature: Double? = nil, chroma: Double? = nil, contrast: Double? = nil,
             lightness: ClosedRange<Double>? = nil, seeds: [(Double, Double, Double)] = []) {
            self.name = name
            self.keywords = keywords
            self.style = style
            self.harmony = harmony
            self.temperature = temperature
            self.chroma = chroma
            self.contrast = contrast
            self.lightness = lightness
            self.seeds = seeds
        }
    }

    public static let concepts: [Concept] = [
        // Themes
        Concept("Ocean", ["ocean", "sea", "marine", "nautical", "coastal", "wave", "waves"], style: .cool, harmony: .analogous,
                temperature: -0.7, seeds: [(0.45, 0.1, 235), (0.72, 0.11, 200), (0.9, 0.04, 90)]),
        Concept("Beach", ["beach", "sand", "shore", "seaside"], style: .light, harmony: .complementary,
                temperature: 0.2, seeds: [(0.88, 0.06, 85), (0.7, 0.11, 205)]),
        Concept("Forest", ["forest", "woods", "woodland", "jungle", "botanical", "leaf", "leaves"], style: .earthy, harmony: .analogous,
                temperature: 0.1, seeds: [(0.42, 0.09, 145), (0.6, 0.1, 125), (0.35, 0.05, 60)]),
        Concept("Autumn", ["autumn", "fall", "harvest", "pumpkin", "october"], style: .warm, harmony: .analogous,
                temperature: 0.8, chroma: -0.1, seeds: [(0.58, 0.15, 45), (0.72, 0.14, 75), (0.4, 0.09, 30)]),
        Concept("Spring", ["spring", "blossom", "bloom", "floral", "garden"], style: .pastel, harmony: .triadic,
                seeds: [(0.86, 0.08, 350), (0.88, 0.1, 130), (0.9, 0.09, 95)]),
        Concept("Summer", ["summer", "sunny", "sunshine", "citrus"], style: .vivid, harmony: .splitComplementary,
                temperature: 0.5, seeds: [(0.85, 0.16, 95), (0.7, 0.17, 45), (0.7, 0.12, 200)]),
        Concept("Winter", ["winter", "snow", "frost", "icy", "ice", "arctic", "nordic", "scandinavian"], style: .light,
                harmony: .analogous, temperature: -0.8, chroma: -0.3, seeds: [(0.92, 0.03, 230), (0.6, 0.06, 245)]),
        Concept("Sunset", ["sunset", "dusk", "golden hour", "sunrise"], style: .warm, harmony: .analogous,
                temperature: 0.7, seeds: [(0.7, 0.17, 40), (0.6, 0.16, 5), (0.45, 0.12, 320)]),
        Concept("Desert", ["desert", "dune", "canyon", "southwest", "terracotta"], style: .earthy, harmony: .analogous,
                temperature: 0.7, seeds: [(0.65, 0.1, 55), (0.5, 0.11, 40), (0.85, 0.05, 80)]),
        Concept("Tropical", ["tropical", "island", "paradise", "exotic"], style: .vivid, harmony: .triadic,
                seeds: [(0.75, 0.15, 170), (0.7, 0.18, 20), (0.88, 0.15, 100)]),
        Concept("Night", ["night", "midnight", "nocturnal", "moody", "moonlight"], style: .dark, harmony: .analogous,
                temperature: -0.5, contrast: 0.6, seeds: [(0.25, 0.08, 270), (0.45, 0.1, 250)]),
        Concept("Coffee", ["coffee", "espresso", "cafe", "chocolate", "cocoa"], style: .earthy, harmony: .monochromatic,
                temperature: 0.6, seeds: [(0.35, 0.05, 50), (0.6, 0.07, 65), (0.88, 0.04, 80)]),
        Concept("Candy", ["candy", "sweet", "bubblegum", "sugar", "dessert"], style: .pastel, harmony: .triadic,
                chroma: 0.3, seeds: [(0.82, 0.12, 350), (0.86, 0.1, 280), (0.9, 0.1, 180)]),
        Concept("Fire", ["fire", "flame", "lava", "volcano", "heat"], style: .warm, harmony: .analogous,
                temperature: 1, chroma: 0.4, seeds: [(0.6, 0.2, 30), (0.78, 0.17, 65)]),
        Concept("Nature", ["nature", "organic", "natural", "eco", "green", "sustainable"], style: .earthy, harmony: .analogous,
                seeds: [(0.55, 0.1, 140), (0.75, 0.08, 95)]),
        // Moods
        Concept("Luxury", ["luxury", "luxurious", "premium", "elegant", "opulent", "high-end", "upscale"], style: .dark,
                harmony: .complementary, chroma: -0.2, contrast: 0.75, seeds: [(0.22, 0.03, 270), (0.72, 0.11, 85)]),
        Concept("Playful", ["playful", "fun", "kids", "children", "whimsical", "cheerful", "happy", "joyful"], style: .vivid,
                harmony: .triadic, chroma: 0.3, seeds: [(0.75, 0.16, 20), (0.85, 0.16, 100), (0.65, 0.15, 250)]),
        Concept("Calm", ["calm", "serene", "peaceful", "tranquil", "relaxing", "zen", "soothing", "gentle", "soft"],
                style: .muted, harmony: .analogous, chroma: -0.3, contrast: 0.35, seeds: [(0.8, 0.05, 190)]),
        Concept("Cyberpunk", ["cyberpunk", "synthwave", "vaporwave", "futuristic", "sci-fi", "hacker", "arcade"], style: .neon,
                harmony: .complementary, contrast: 0.9, seeds: [(0.7, 0.25, 330), (0.85, 0.15, 195), (0.18, 0.05, 280)]),
        Concept("Editorial", ["editorial", "magazine", "journal", "newspaper", "print", "literary", "typographic"], style: .muted,
                harmony: .complementary, chroma: -0.2, contrast: 0.85, seeds: [(0.2, 0.01, 60), (0.96, 0.01, 85), (0.55, 0.14, 30)]),
        Concept("Healthcare", ["healthcare", "health", "medical", "clinic", "hospital", "wellness", "pharma", "care"], style: .light,
                harmony: .analogous, temperature: -0.4, chroma: -0.1, seeds: [(0.6, 0.1, 200), (0.72, 0.1, 160)]),
        Concept("Finance", ["finance", "financial", "bank", "banking", "fintech", "trust", "insurance", "investment"],
                style: .balanced, harmony: .complementary, temperature: -0.3, chroma: -0.15, contrast: 0.7,
                seeds: [(0.35, 0.1, 255), (0.7, 0.13, 155)]),
        Concept("Tech", ["tech", "technology", "startup", "saas", "software", "digital", "app"], style: .balanced,
                harmony: .splitComplementary, temperature: -0.3, contrast: 0.7, seeds: [(0.55, 0.2, 270)]),
        Concept("Corporate", ["corporate", "business", "professional", "enterprise", "consulting"], style: .muted,
                harmony: .complementary, temperature: -0.3, contrast: 0.7, seeds: [(0.4, 0.09, 250)]),
        Concept("Retro", ["retro", "vintage", "70s", "seventies", "nostalgic", "mid-century", "groovy"], style: .earthy,
                harmony: .analogous, temperature: 0.6, seeds: [(0.7, 0.13, 70), (0.55, 0.13, 40), (0.5, 0.08, 170)]),
        Concept("Romantic", ["romantic", "love", "valentine", "wedding", "blush"], style: .pastel, harmony: .analogous,
                temperature: 0.3, seeds: [(0.8, 0.09, 5), (0.6, 0.13, 355)]),
        Concept("Minimal", ["minimal", "minimalist", "clean", "simple", "monochrome", "understated"], style: .muted,
                harmony: .monochromatic, chroma: -0.5, contrast: 0.8),
        Concept("Bold", ["bold", "loud", "energetic", "striking", "dramatic", "powerful", "vibrant"], style: .vivid,
                chroma: 0.4, contrast: 0.9),
        // Style words
        Concept("Pastel", ["pastel", "pastels", "airy"], style: .pastel),
        Concept("Neon", ["neon", "fluorescent", "glowing", "electric"], style: .neon),
        Concept("Vivid", ["vivid", "saturated", "bright", "colorful", "colourful", "punchy"], style: .vivid),
        Concept("Muted", ["muted", "dusty", "desaturated", "subdued", "faded", "washed"], style: .muted),
        Concept("Dark", ["dark", "deep", "dark mode", "shadowy"], style: .dark),
        Concept("Light", ["light", "pale", "light mode", "bright white"], style: .light),
        Concept("Earthy", ["earthy", "earth", "rustic", "clay"], style: .earthy),
        Concept("Warm", ["warm", "cozy", "cosy"], style: .warm, temperature: 0.8),
        Concept("Cool", ["cool", "cold", "crisp", "fresh"], style: .cool, temperature: -0.8),
        // Harmony words
        Concept("Monochromatic", ["monochromatic", "single hue", "one color", "tonal"], harmony: .monochromatic),
        Concept("Shades", ["shades", "ramp", "scale", "gradient"], harmony: .shades),
        Concept("Complementary", ["complementary", "contrasting", "opposite"], harmony: .complementary),
        Concept("Analogous", ["analogous", "harmonious", "cohesive"], harmony: .analogous),
        Concept("Triadic", ["triadic", "triad"], harmony: .triadic),
        Concept("Split complementary", ["split complementary", "split-complementary"], harmony: .splitComplementary),
        Concept("Tetradic", ["tetradic", "rectangle", "square harmony"], harmony: .tetradic),
        Concept("High contrast", ["high contrast", "accessible", "readable", "legible"], contrast: 0.95),
        Concept("Low contrast", ["low contrast", "subtle"], contrast: 0.2),
        // Color words
        Concept("Red", ["red", "crimson", "scarlet"], seeds: [(0.58, 0.2, 27)]),
        Concept("Orange", ["orange", "tangerine"], seeds: [(0.72, 0.17, 55)]),
        Concept("Yellow", ["yellow", "gold", "golden", "mustard"], seeds: [(0.85, 0.16, 95)]),
        Concept("Green", ["emerald", "lime", "mint", "sage", "olive"], seeds: [(0.65, 0.15, 145)]),
        Concept("Teal", ["teal", "turquoise", "aqua", "cyan"], seeds: [(0.7, 0.12, 195)]),
        Concept("Blue", ["blue", "navy", "cobalt", "azure", "sky"], seeds: [(0.55, 0.17, 255)]),
        Concept("Purple", ["purple", "violet", "lavender", "plum", "lilac", "indigo"], seeds: [(0.55, 0.18, 300)]),
        Concept("Pink", ["pink", "magenta", "rose", "fuchsia"], seeds: [(0.7, 0.17, 350)]),
        Concept("Brown", ["brown", "tan", "beige", "wood", "wooden"], seeds: [(0.5, 0.07, 60)]),
        Concept("Gray", ["gray", "grey", "silver", "slate", "charcoal"], seeds: [(0.55, 0.01, 250)]),
    ]

    public static func parse(_ text: String) -> PaletteIntent {
        let lowered = " " + text.lowercased()
            .replacingOccurrences(of: #"[^a-z0-9\- ]"#, with: " ", options: .regularExpression) + " "
        var intent = PaletteIntent()
        var matchedKeywordRanges: [Range<String.Index>] = []
        // Longer keywords first so "split complementary" wins over "complementary".
        let ordered = concepts.flatMap { c in c.keywords.map { (c, $0) } }.sorted { $0.1.count > $1.1.count }
        var matchedNames: [String] = []
        for (concept, keyword) in ordered {
            guard let range = lowered.range(of: " \(keyword) ") ?? lowered.range(of: " \(keyword)s ") else { continue }
            // Overlap is checked on the word itself, without the delimiting
            // spaces, so adjacent keywords ("calm ocean") both match.
            let word = lowered.index(after: range.lowerBound)..<lowered.index(before: range.upperBound)
            if matchedKeywordRanges.contains(where: { $0.overlaps(word) }) { continue }
            let negated = isNegated(lowered, before: range.lowerBound)
            matchedKeywordRanges.append(word)
            guard !negated else {
                matchedNames.append("not \(concept.name.lowercased())")
                continue
            }
            if matchedNames.contains(concept.name) { continue }
            matchedNames.append(concept.name)
            // Earlier (more specific) matches take precedence for scalar fields.
            if intent.style == nil { intent.style = concept.style }
            if intent.harmony == nil { intent.harmony = concept.harmony }
            if let t = concept.temperature { intent.temperature = intent.temperature.map { ($0 + t) / 2 } ?? t }
            if let c = concept.chroma { intent.chroma = intent.chroma.map { ($0 + c) / 2 } ?? c }
            if let c = concept.contrast { intent.contrast = max(intent.contrast ?? 0, c) }
            if let l = concept.lightness { intent.lightnessRange = l }
            for (l, c, h) in concept.seeds where intent.seedColors.count < 6 {
                intent.seedColors.append(GamutMapper.strictlyReduceChroma(ColorValue(oklch: OKLCH(l: l, c: c, h: h)), to: .sRGB))
            }
        }
        if lowered.contains(" ui ") || lowered.contains(" design system ") || lowered.contains(" interface ") || lowered.contains(" dashboard ") {
            intent.semantic = true
            matchedNames.append("UI roles")
        }
        intent.matchedConcepts = matchedNames
        return intent
    }

    private static func isNegated(_ text: String, before index: String.Index) -> Bool {
        let prefix = text[..<index].suffix(12)
        return prefix.hasSuffix(" no") || prefix.hasSuffix(" not") || prefix.hasSuffix(" without") || prefix.hasSuffix(" non")
    }

    /// A stable seed for a description so the same words give the same palette.
    public static func seed(for text: String) -> UInt64 {
        StableHash.fnv1a(text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
