import Foundation
import ColorEngine

/// The small, clearly labeled sample set seeded on first launch so the library
/// is demonstrable. Samples carry `isSample`, the "Sample" tag and fixed IDs;
/// users can delete them, and Settings can restore them.
public enum SamplePalettes {
    private static func make(_ id: String, _ name: String, _ notes: String, _ entries: [(String, SemanticRole?)],
                             tags: [String], favorite: Bool = false) -> PaletteDocument {
        let swatches = entries.compactMap { hex, role -> Swatch? in
            guard let color = ColorValue(hex: hex) else { return nil }
            return Swatch(color: color, role: role)
        }
        let date = Date(timeIntervalSince1970: 1_788_000_000)
        return PaletteDocument(id: UUID(uuidString: id) ?? UUID(), name: name, notes: notes, tags: ["Sample"] + tags,
                               swatches: swatches, isFavorite: favorite, project: "Samples", collection: nil,
                               createdAt: date, updatedAt: date, isSample: true, source: .sample)
    }

    public static let all: [PaletteDocument] = [
        make("5A1D0C3E-0001-4C1B-9F00-000000000001", "Harbor at Dusk",
             "Cool harbor blues warmed by a single lantern orange.",
             [("#12344A", nil), ("#2F5D73", nil), ("#8FB8C9", nil), ("#F2E6D0", nil), ("#E0833F", nil)],
             tags: ["cool", "complementary"], favorite: true),
        make("5A1D0C3E-0001-4C1B-9F00-000000000002", "Terracotta Studio",
             "Plaster, clay and charcoal for warm editorial layouts.",
             [("#F3EDE4", nil), ("#D9C2A6", nil), ("#C4623F", nil), ("#6B3A2A", nil), ("#2E3033", nil)],
             tags: ["earthy", "warm"]),
        make("5A1D0C3E-0001-4C1B-9F00-000000000003", "Citrus Grove",
             "Sunny yellows and oranges grounded by deep leaf greens.",
             [("#FFF8E1", nil), ("#F6C945", nil), ("#F28C28", nil), ("#3E8E5E", nil), ("#1F3A2E", nil)],
             tags: ["vivid", "summer"]),
        make("5A1D0C3E-0001-4C1B-9F00-000000000004", "Nocturne Interface",
             "A dark-mode UI set with semantic roles and AA text contrast.",
             [("#121521", .background), ("#1C2030", .surface), ("#EEF0F7", .text), ("#7C8CFF", .primary),
              ("#FF7AB6", .accent), ("#4CC38A", .success), ("#F2C14E", .warning), ("#FF6B6B", .destructive)],
             tags: ["ui", "dark", "semantic"]),
        make("5A1D0C3E-0001-4C1B-9F00-000000000005", "Porcelain Ramp",
             "A single-hue blue scale from porcelain to ink.",
             [("#EEF3FB", nil), ("#C9D8F2", nil), ("#95B2E6", nil), ("#5B84D0", nil), ("#2F5AA8", nil), ("#1B3566", nil)],
             tags: ["shades", "blue"]),
        make("5A1D0C3E-0001-4C1B-9F00-000000000006", "Meadow Pastels",
             "Soft spring tints for illustration backgrounds.",
             [("#F9D5E5", nil), ("#EEE3F9", nil), ("#D4F0E4", nil), ("#FFF1C9", nil), ("#CFE6FB", nil)],
             tags: ["pastel", "spring"]),
        make("5A1D0C3E-0001-4C1B-9F00-000000000007", "Editorial Ink",
             "Newsprint neutrals with a single signal red.",
             [("#F7F4EE", nil), ("#1B1B1F", nil), ("#C8102E", nil), ("#6E6A64", nil), ("#D9D4CA", nil)],
             tags: ["editorial", "minimal"]),
        make("5A1D0C3E-0001-4C1B-9F00-000000000008", "Neon Arcade",
             "Electric accents on a near-black stage.",
             [("#0D0B1E", nil), ("#FF2E88", nil), ("#25F4EE", nil), ("#FFE45C", nil), ("#8A5CFF", nil)],
             tags: ["neon", "cyberpunk"]),
    ]
}
