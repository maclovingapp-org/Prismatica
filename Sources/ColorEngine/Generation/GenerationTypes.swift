import Foundation

/// Design roles a swatch can play in semantic mode.
public enum SemanticRole: String, CaseIterable, Codable, Sendable, Identifiable {
    case background
    case surface
    case text
    case mutedText
    case primary
    case secondary
    case accent
    case success
    case warning
    case destructive
    case info
    case border

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .background: "Background"
        case .surface: "Surface"
        case .text: "Text"
        case .mutedText: "Muted Text"
        case .primary: "Primary"
        case .secondary: "Secondary"
        case .accent: "Accent"
        case .success: "Success"
        case .warning: "Warning"
        case .destructive: "Destructive"
        case .info: "Info"
        case .border: "Border"
        }
    }

    public var tokenName: String {
        switch self {
        case .mutedText: "text-muted"
        default: rawValue
        }
    }

    public var isNeutral: Bool {
        [.background, .surface, .text, .mutedText, .border].contains(self)
    }

    public var isStatus: Bool { [.success, .warning, .destructive, .info].contains(self) }

    /// The roles used for a semantic palette of `size` swatches, in position order.
    /// Roles are added in priority order so small palettes keep the essentials.
    /// Beyond the twelve distinct roles, extra positions become variants of
    /// brand, status and surface roles (e.g. a second accent).
    public static func defaultRoles(forSize size: Int) -> [SemanticRole] {
        let distinct = distinctRoles(forSize: min(size, allCases.count))
        guard size > distinct.count else { return distinct }
        let variants: [SemanticRole] = [.secondary, .accent, .success, .warning, .destructive, .info, .primary, .surface]
        return distinct + (0..<(size - distinct.count)).map { variants[$0 % variants.count] }
    }

    private static func distinctRoles(forSize size: Int) -> [SemanticRole] {
        let priority: [SemanticRole] = [
            .background, .text, .primary, .accent, .surface, .secondary,
            .success, .warning, .destructive, .info, .border, .mutedText,
        ]
        let chosen = Set(priority.prefix(max(0, min(size, priority.count))))
        // Present in a readable order: neutrals, brand, status.
        let displayOrder: [SemanticRole] = [
            .background, .surface, .border, .mutedText, .text,
            .primary, .secondary, .accent, .success, .warning, .destructive, .info,
        ]
        return displayOrder.filter { chosen.contains($0) }
    }
}

public enum SemanticTheme: String, CaseIterable, Codable, Sendable, Identifiable {
    case automatic, light, dark
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// User-adjustable tendencies layered on top of a style profile.
public struct GenerationPreferences: Codable, Hashable, Sendable {
    /// −1 (cool) … +1 (warm). 0 = no preference.
    public var temperature: Double = 0
    /// −1 (softer) … +1 (more saturated). Shifts the profile's chroma envelope.
    public var chroma: Double = 0
    /// Allowed OKLCH lightness range, intersected with the profile envelope.
    public var lightnessRange: ClosedRange<Double> = 0...1
    /// 0 (gentle, close values) … 1 (dramatic lightness spread).
    public var contrast: Double = 0.5
    /// 0 (tight to the template) … 1 (adventurous hue wander, stronger novelty).
    public var diversity: Double = 0.5

    public init() {}

    public static let neutral = GenerationPreferences()

    public var isDefault: Bool { self == .neutral }
}

/// Everything the generator needs. Identical requests (including `seed`)
/// always produce identical palettes.
public struct GenerationRequest: Codable, Hashable, Sendable {
    public var size: Int
    /// Locked colors by position. They are reproduced exactly.
    public var locked: [Int: ColorValue]
    /// Soft inspiration colors: they influence base hue and envelopes but are
    /// not placed in the palette.
    public var seedColors: [ColorValue]
    public var harmony: HarmonyMethod
    public var customHarmony: CustomHarmony
    public var style: StyleProfile
    public var preferences: GenerationPreferences
    public var gamut: RGBSpace
    /// Semantic roles per position; nil disables semantic mode.
    public var roles: [SemanticRole]?
    public var semanticTheme: SemanticTheme
    public var textContrast: Contrast.Threshold
    /// Recently shown palettes, used to steer away from near-repeats.
    public var recentPalettes: [[ColorValue]]
    public var seed: UInt64

    public init(size: Int = 5,
                locked: [Int: ColorValue] = [:],
                seedColors: [ColorValue] = [],
                harmony: HarmonyMethod = .automatic,
                customHarmony: CustomHarmony = CustomHarmony(),
                style: StyleProfile = .balanced,
                preferences: GenerationPreferences = .neutral,
                gamut: RGBSpace = .sRGB,
                roles: [SemanticRole]? = nil,
                semanticTheme: SemanticTheme = .automatic,
                textContrast: Contrast.Threshold = .aaNormal,
                recentPalettes: [[ColorValue]] = [],
                seed: UInt64) {
        let clampedSize = min(max(size, Self.minimumSize), Self.maximumSize)
        self.size = clampedSize
        self.locked = locked.filter { $0.key >= 0 && $0.key < clampedSize }
        self.seedColors = seedColors
        self.harmony = harmony
        self.customHarmony = customHarmony
        self.style = style
        self.preferences = preferences
        self.gamut = gamut
        self.roles = roles.map { Array($0.prefix(clampedSize)) }
        self.semanticTheme = semanticTheme
        self.textContrast = textContrast
        self.recentPalettes = recentPalettes
        self.seed = seed
    }

    public static let minimumSize = 2
    /// Palettes hold 2…20 swatches; 5 is the default.
    public static let maximumSize = 20
    public static let defaultSize = 5
}

/// Named scoring terms, used for diagnostics and debugging.
public enum ScoreTerm: String, CaseIterable, Codable, Sendable, Identifiable {
    case harmony, separation, lightnessRhythm, chromaBalance, temperature, profileFit
    case duplicates, gamutFragility, novelty, aesthetic, semantic

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .harmony: "Harmony fit"
        case .separation: "Separation"
        case .lightnessRhythm: "Lightness rhythm"
        case .chromaBalance: "Chroma balance"
        case .temperature: "Temperature fit"
        case .profileFit: "Style fit"
        case .duplicates: "Duplicate avoidance"
        case .gamutFragility: "Gamut robustness"
        case .novelty: "Novelty"
        case .aesthetic: "Aesthetic prior"
        case .semantic: "Role constraints"
        }
    }

    public var explanation: String {
        switch self {
        case .harmony: "How closely chromatic hues sit on the chosen harmony template."
        case .separation: "Minimum and typical perceptual distance (ΔEOK) between swatches."
        case .lightnessRhythm: "Whether lightness spans the requested range in even, useful steps."
        case .chromaBalance: "Whether chroma suits the style, with enough variety to create hierarchy."
        case .temperature: "Whether the palette's warmth matches the temperature preference."
        case .profileFit: "Share of swatches inside the style profile's lightness/chroma/hue envelope."
        case .duplicates: "Penalty for pairs that are nearly indistinguishable."
        case .gamutFragility: "Penalty for colors at the gamut edge or that change a lot when mapped to sRGB."
        case .novelty: "Distance from palettes generated recently in this session."
        case .aesthetic: "Penalties for equally loud swatches, muddy mid-tones, accidental grays and outliers."
        case .semantic: "Share of role constraints (contrast, distinctness, status hue) that are satisfied."
        }
    }
}

public struct TermScore: Codable, Hashable, Sendable {
    public var score: Double
    public var weight: Double
}

/// A single semantic constraint and whether the palette satisfies it.
public struct ConstraintOutcome: Codable, Hashable, Sendable, Identifiable {
    public var id: String { summary }
    public var summary: String
    public var satisfied: Bool
    public var measured: String
}

/// Why the generator chose what it chose.
public struct GenerationDiagnostics: Codable, Hashable, Sendable {
    public var seed: UInt64
    public var templateName: String
    public var baseHue: Double
    public var terms: [ScoreTerm: TermScore]
    public var total: Double
    public var candidatesEvaluated: Int
    public var refinementSteps: Int
    public var durationMilliseconds: Double
    public var constraints: [ConstraintOutcome]

    public var unsatisfiedConstraints: [ConstraintOutcome] { constraints.filter { !$0.satisfied } }

    public var debugDescription: String {
        var lines = [String(format: "seed=%llu template=%@ base=%.1f° total=%.4f (%d candidates, %d refinement steps, %.1f ms)",
                            seed, templateName, baseHue, total, candidatesEvaluated, refinementSteps, durationMilliseconds)]
        for term in ScoreTerm.allCases {
            guard let t = terms[term] else { continue }
            lines.append(String(format: "  %-18@ %.3f × %.2f", term.rawValue as NSString, t.score, t.weight))
        }
        for c in constraints {
            lines.append("  [\(c.satisfied ? "ok" : "FAIL")] \(c.summary) — \(c.measured)")
        }
        return lines.joined(separator: "\n")
    }
}

public struct GenerationResult: Codable, Hashable, Sendable {
    public var colors: [ColorValue]
    public var roles: [SemanticRole]?
    public var diagnostics: GenerationDiagnostics
}
