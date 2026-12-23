import Foundation
import ColorEngine

/// A color in a palette, with its editorial metadata.
public struct Swatch: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var color: ColorValue
    /// User-assigned name; nil means "use the nearest named color".
    public var customName: String?
    public var role: SemanticRole?
    public var isLocked: Bool

    public init(id: UUID = UUID(), color: ColorValue, customName: String? = nil,
                role: SemanticRole? = nil, isLocked: Bool = false) {
        self.id = id
        self.color = color
        self.customName = customName
        self.role = role
        self.isLocked = isLocked
    }

    public var displayName: String {
        if let customName, !customName.trimmingCharacters(in: .whitespaces).isEmpty { return customName }
        return ColorNaming.name(for: color)
    }
}

/// Where a palette came from, kept for provenance and "regenerate like this".
public enum PaletteSource: Codable, Hashable, Sendable {
    case generated(seed: UInt64, harmony: HarmonyMethod, style: StyleProfile)
    case image(filename: String)
    case imported(format: String)
    case manual
    case sample

    public var summary: String {
        switch self {
        case let .generated(seed, harmony, style): "Generated · \(style.displayName) · \(harmony.displayName) · seed \(seed)"
        case let .image(filename): "Extracted from \(filename)"
        case let .imported(format): "Imported from \(format)"
        case .manual: "Created by hand"
        case .sample: "Prismatica sample"
        }
    }
}

/// The value type used throughout the app and by import/export. The library
/// persists it through `StoredPalette` (SwiftData).
public struct PaletteDocument: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var notes: String
    public var tags: [String]
    public var swatches: [Swatch]
    public var isFavorite: Bool
    public var project: String?
    public var collection: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var isSample: Bool
    public var source: PaletteSource

    public init(id: UUID = UUID(), name: String = "Untitled Palette", notes: String = "", tags: [String] = [],
                swatches: [Swatch], isFavorite: Bool = false, project: String? = nil, collection: String? = nil,
                createdAt: Date = Date(), updatedAt: Date = Date(), isSample: Bool = false,
                source: PaletteSource = .manual) {
        self.id = id
        self.name = name
        self.notes = notes
        self.tags = tags
        self.swatches = swatches
        self.isFavorite = isFavorite
        self.project = project
        self.collection = collection
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isSample = isSample
        self.source = source
    }

    public init(name: String, colors: [ColorValue], source: PaletteSource = .manual) {
        self.init(name: name, swatches: colors.map { Swatch(color: $0) }, source: source)
    }

    public var colors: [ColorValue] { swatches.map(\.color) }

    /// Whether any swatch lies outside sRGB (so exports must state their space).
    public var containsWideGamut: Bool { colors.contains { !$0.isInGamut(.sRGB) } }

    /// Stable, filename-safe slug.
    public var slug: String {
        let allowed = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let collapsed = String(allowed).split(separator: "-").joined(separator: "-")
        return collapsed.isEmpty ? "palette" : collapsed
    }
}
