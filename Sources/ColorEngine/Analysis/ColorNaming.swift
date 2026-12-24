import Foundation

/// Nearest-name lookup for swatch labels.
///
/// The dictionary combines the CSS Color 4 named colors (§ 6.1) with a set of
/// Prismatica's own descriptive names. Matching uses ΔEOK, so names follow
/// perceived rather than numeric similarity.
public enum ColorNaming {
    public struct Entry: Sendable, Hashable {
        public let name: String
        public let color: ColorValue
    }

    static let raw: [(String, UInt32)] = [
        ("Alice Blue", 0xF0F8FF),
        ("Antique White", 0xFAEBD7),
        ("Aqua", 0x00FFFF),
        ("Aquamarine", 0x7FFFD4),
        ("Azure", 0xF0FFFF),
        ("Beige", 0xF5F5DC),
        ("Bisque", 0xFFE4C4),
        ("Black", 0x000000),
        ("Blanched Almond", 0xFFEBCD),
        ("Blue", 0x0000FF),
        ("Blue Violet", 0x8A2BE2),
        ("Brown", 0xA52A2A),
        ("Burlywood", 0xDEB887),
        ("Cadet Blue", 0x5F9EA0),
        ("Chartreuse", 0x7FFF00),
        ("Chocolate", 0xD2691E),
        ("Coral", 0xFF7F50),
        ("Cornflower Blue", 0x6495ED),
        ("Cornsilk", 0xFFF8DC),
        ("Crimson", 0xDC143C),
        ("Dark Blue", 0x00008B),
        ("Dark Cyan", 0x008B8B),
        ("Dark Goldenrod", 0xB8860B),
        ("Dark Gray", 0xA9A9A9),
        ("Dark Green", 0x006400),
        ("Dark Khaki", 0xBDB76B),
        ("Dark Magenta", 0x8B008B),
        ("Dark Olive Green", 0x556B2F),
        ("Dark Orange", 0xFF8C00),
        ("Dark Orchid", 0x9932CC),
        ("Dark Red", 0x8B0000),
        ("Dark Salmon", 0xE9967A),
        ("Dark Sea Green", 0x8FBC8F),
        ("Dark Slate Blue", 0x483D8B),
        ("Dark Slate Gray", 0x2F4F4F),
        ("Dark Turquoise", 0x00CED1),
        ("Dark Violet", 0x9400D3),
        ("Deep Pink", 0xFF1493),
        ("Deep Sky Blue", 0x00BFFF),
        ("Dim Gray", 0x696969),
        ("Dodger Blue", 0x1E90FF),
        ("Firebrick", 0xB22222),
        ("Floral White", 0xFFFAF0),
        ("Forest Green", 0x228B22),
        ("Gainsboro", 0xDCDCDC),
        ("Ghost White", 0xF8F8FF),
        ("Gold", 0xFFD700),
        ("Goldenrod", 0xDAA520),
        ("Gray", 0x808080),
        ("Green", 0x008000),
        ("Green Yellow", 0xADFF2F),
        ("Honeydew", 0xF0FFF0),
        ("Hot Pink", 0xFF69B4),
        ("Indian Red", 0xCD5C5C),
        ("Indigo", 0x4B0082),
        ("Ivory", 0xFFFFF0),
        ("Khaki", 0xF0E68C),
        ("Lavender", 0xE6E6FA),
        ("Lavender Blush", 0xFFF0F5),
        ("Lawn Green", 0x7CFC00),
        ("Lemon Chiffon", 0xFFFACD),
        ("Light Blue", 0xADD8E6),
        ("Light Coral", 0xF08080),
        ("Light Cyan", 0xE0FFFF),
        ("Light Goldenrod", 0xFAFAD2),
        ("Light Gray", 0xD3D3D3),
        ("Light Green", 0x90EE90),
        ("Light Pink", 0xFFB6C1),
        ("Light Salmon", 0xFFA07A),
        ("Light Sea Green", 0x20B2AA),
        ("Light Sky Blue", 0x87CEFA),
        ("Light Slate Gray", 0x778899),
        ("Light Steel Blue", 0xB0C4DE),
        ("Light Yellow", 0xFFFFE0),
        ("Lime", 0x00FF00),
        ("Lime Green", 0x32CD32),
        ("Linen", 0xFAF0E6),
        ("Magenta", 0xFF00FF),
        ("Maroon", 0x800000),
        ("Medium Aquamarine", 0x66CDAA),
        ("Medium Blue", 0x0000CD),
        ("Medium Orchid", 0xBA55D3),
        ("Medium Purple", 0x9370DB),
        ("Medium Sea Green", 0x3CB371),
        ("Medium Slate Blue", 0x7B68EE),
        ("Medium Spring Green", 0x00FA9A),
        ("Medium Turquoise", 0x48D1CC),
        ("Medium Violet Red", 0xC71585),
        ("Midnight Blue", 0x191970),
        ("Mint Cream", 0xF5FFFA),
        ("Misty Rose", 0xFFE4E1),
        ("Moccasin", 0xFFE4B5),
        ("Navajo White", 0xFFDEAD),
        ("Navy", 0x000080),
        ("Old Lace", 0xFDF5E6),
        ("Olive", 0x808000),
        ("Olive Drab", 0x6B8E23),
        ("Orange", 0xFFA500),
        ("Orange Red", 0xFF4500),
        ("Orchid", 0xDA70D6),
        ("Pale Goldenrod", 0xEEE8AA),
        ("Pale Green", 0x98FB98),
        ("Pale Turquoise", 0xAFEEEE),
        ("Pale Violet Red", 0xDB7093),
        ("Papaya Whip", 0xFFEFD5),
        ("Peach Puff", 0xFFDAB9),
        ("Peru", 0xCD853F),
        ("Pink", 0xFFC0CB),
        ("Plum", 0xDDA0DD),
        ("Powder Blue", 0xB0E0E6),
        ("Purple", 0x800080),
        ("Rebecca Purple", 0x663399),
        ("Red", 0xFF0000),
        ("Rosy Brown", 0xBC8F8F),
        ("Royal Blue", 0x4169E1),
        ("Saddle Brown", 0x8B4513),
        ("Salmon", 0xFA8072),
        ("Sandy Brown", 0xF4A460),
        ("Sea Green", 0x2E8B57),
        ("Seashell", 0xFFF5EE),
        ("Sienna", 0xA0522D),
        ("Silver", 0xC0C0C0),
        ("Sky Blue", 0x87CEEB),
        ("Slate Blue", 0x6A5ACD),
        ("Slate Gray", 0x708090),
        ("Snow", 0xFFFAFA),
        ("Spring Green", 0x00FF7F),
        ("Steel Blue", 0x4682B4),
        ("Tan", 0xD2B48C),
        ("Teal", 0x008080),
        ("Thistle", 0xD8BFD8),
        ("Tomato", 0xFF6347),
        ("Turquoise", 0x40E0D0),
        ("Violet", 0xEE82EE),
        ("Wheat", 0xF5DEB3),
        ("White", 0xFFFFFF),
        ("White Smoke", 0xF5F5F5),
        ("Yellow", 0xFFFF00),
        ("Yellow Green", 0x9ACD32),
        ("Ink", 0x1B1F2A),
        ("Graphite", 0x3B3F46),
        ("Charcoal", 0x2E3033),
        ("Obsidian", 0x14151A),
        ("Pewter", 0x8E9297),
        ("Fog", 0xD9DCDF),
        ("Porcelain", 0xF3F1EC),
        ("Bone", 0xE8E2D4),
        ("Parchment", 0xF1E7CF),
        ("Oat", 0xD9C9A8),
        ("Sand", 0xC9B28A),
        ("Clay", 0xB56A4C),
        ("Terracotta", 0xC4623F),
        ("Rust", 0xA2472A),
        ("Brick", 0x8F3527),
        ("Oxblood", 0x5C1A1B),
        ("Wine", 0x6E1F3A),
        ("Plum Jam", 0x5A2448),
        ("Mulberry", 0x7B2D5B),
        ("Orchid Mist", 0xC9A3C9),
        ("Lilac", 0xB9A6D9),
        ("Iris", 0x5B5BD6),
        ("Ultramarine", 0x2D3AB7),
        ("Cobalt", 0x1F4FB8),
        ("Denim", 0x3B5B8F),
        ("Harbor", 0x2F5D73),
        ("Deep Sea", 0x12344A),
        ("Lagoon", 0x1B8A8F),
        ("Seafoam", 0x8FD6C1),
        ("Mint", 0xA8E6C5),
        ("Jade", 0x2E9F75),
        ("Emerald", 0x138A5C),
        ("Fern", 0x4F8A3C),
        ("Moss", 0x6B7A3A),
        ("Olive Grove", 0x7B7A3D),
        ("Sage", 0xA7B59A),
        ("Pistachio", 0xB8D98C),
        ("Chartreuse Glow", 0xC6E63C),
        ("Citron", 0xDCD74A),
        ("Lemon", 0xF4E04D),
        ("Butter", 0xF7E3A1),
        ("Honey", 0xE0A63A),
        ("Amber", 0xE38B1C),
        ("Marigold", 0xF0A02B),
        ("Tangerine", 0xF27A2E),
        ("Apricot", 0xF6B48A),
        ("Peach", 0xF7C3A1),
        ("Blush", 0xF2C6C2),
        ("Rose", 0xE37F8F),
        ("Coral Reef", 0xF06B5C),
        ("Poppy", 0xE2412F),
        ("Cherry", 0xC21F3A),
        ("Raspberry", 0xC5285F),
        ("Fuchsia", 0xD12D8F),
        ("Magenta Pop", 0xE53BC2),
        ("Bubblegum", 0xF59AC9),
        ("Mauve", 0xA07A8F),
        ("Dusty Rose", 0xC58F8F),
        ("Cocoa", 0x6B4A3A),
        ("Espresso", 0x3B2A22),
        ("Walnut", 0x5D4030),
        ("Caramel", 0xB8743D),
        ("Mustard", 0xC9A227),
        ("Ochre", 0xC08A2C),
        ("Khaki Drab", 0x9A9061),
        ("Slate", 0x5A6472),
        ("Steel", 0x7A8794),
        ("Glacier", 0xCFE4EE),
        ("Dusty Teal", 0x7AAEB5),
        ("Powder Teal", 0xA6CFD3),
        ("Slate Teal", 0x52808A),
        ("Ice", 0xE8F3F7),
        ("Sky Wash", 0xBFE0F5),
        ("Azure Ray", 0x3B8FE6),
        ("Electric Blue", 0x2F6BFF),
        ("Neon Lime", 0x9DFF3C),
        ("Neon Pink", 0xFF4FB8),
        ("Cyber Cyan", 0x22E6F0),
        ("Laser Lemon", 0xFFF04A),
        ("Midnight", 0x101A33),
        ("Nightshade", 0x2B1D3F),
        ("Aubergine", 0x3D1F3A),
        ("Twilight", 0x4B4E8C),
        ("Periwinkle", 0x8E9AE6),
        ("Lavender Haze", 0xCFC6EF),
        ("Pearl", 0xF4F1F6),
        ("Snowdrift", 0xF7F8FA),
        ("Chalk", 0xEDEDEA),
    ]

    public static let entries: [Entry] = raw.map { name, hex in
        Entry(name: name, color: ColorValue(r8: Int((hex >> 16) & 0xFF), g8: Int((hex >> 8) & 0xFF), b8: Int(hex & 0xFF)))
    }

    /// Below this chroma an entry is a neutral name: a gray, white or black.
    public static let neutralEntryChroma = 0.012

    /// The closest named color.
    public static func name(for color: ColorValue) -> String {
        candidates(for: color).min { $0.color.distance(to: color) < $1.color.distance(to: color) }?.name ?? color.hex
    }

    /// The closest named colors, nearest first. A color with visible chroma
    /// (`OKLCH.nearNeutralThreshold` or more) never gets a neutral name, even
    /// when a gray is numerically closer: people name a tinted color by its hue.
    /// A clearly colored one gets a name of about its own hue, and a gray gets no
    /// strongly tinted name.
    public static func nearest(to color: ColorValue, count: Int) -> [Entry] {
        Array(candidates(for: color).sorted { $0.color.distance(to: color) < $1.color.distance(to: color) }.prefix(count))
    }

    private static let tintedEntries = entries.filter { $0.color.oklch.c >= neutralEntryChroma }
    private static let nearNeutralEntries = entries.filter { $0.color.oklch.c < OKLCH.nearNeutralThreshold }

    /// Above this chroma people see which hue a color has, however dark it is.
    static let clearHueChroma = 0.05
    /// A name further around the wheel than this is another color: a dark green isn't "Espresso".
    static let largestHueDifference = 45.0

    private static func candidates(for color: ColorValue) -> [Entry] {
        let lch = color.oklch
        if lch.c < neutralEntryChroma { return nearNeutralEntries }
        guard lch.c >= OKLCH.nearNeutralThreshold else { return entries }
        guard lch.c >= clearHueChroma else { return tintedEntries }
        let sameHue = tintedEntries.filter { entry in
            let turn = abs(entry.color.oklch.h - lch.h).truncatingRemainder(dividingBy: 360)
            return min(turn, 360 - turn) <= largestHueDifference
        }
        return sameHue.isEmpty ? tintedEntries : sameHue
    }

    /// Lowercase and without spaces, for finding a color by its name.
    private static let byCompactName = Dictionary(entries.map { ($0.name.lowercased().replacingOccurrences(of: " ", with: ""), $0) },
                                                  uniquingKeysWith: { first, _ in first })

    public static func entry(compactName: String) -> Entry? { byCompactName[compactName] }
}
