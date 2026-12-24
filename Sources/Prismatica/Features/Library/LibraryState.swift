import SwiftUI
import ColorEngine
import PrismaticaCore

enum LibraryViewMode: String, CaseIterable, Identifiable {
    case grid, list
    var id: String { rawValue }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case updated, created, name, colorCount
    var id: String { rawValue }
    var title: String {
        switch self {
        case .updated: "Date Modified"
        case .created: "Date Created"
        case .name: "Name"
        case .colorCount: "Number of Colors"
        }
    }
}

enum LibraryDateFilter: String, CaseIterable, Identifiable {
    case any, week, month, year
    var id: String { rawValue }
    var title: String {
        switch self {
        case .any: "Any Time"
        case .week: "Past Week"
        case .month: "Past Month"
        case .year: "Past Year"
        }
    }

    func includes(_ date: Date, now: Date = Date()) -> Bool {
        switch self {
        case .any: true
        case .week: date > now.addingTimeInterval(-7 * 86_400)
        case .month: date > now.addingTimeInterval(-31 * 86_400)
        case .year: date > now.addingTimeInterval(-366 * 86_400)
        }
    }
}

/// Browsing state for the Library workspace (per window).
@Observable
final class LibraryState {
    var searchText = ""
    var viewMode: LibraryViewMode = LibraryViewMode(rawValue: UserDefaults.standard.string(forKey: PreferenceKey.libraryViewMode) ?? "") ?? .grid {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: PreferenceKey.libraryViewMode) }
    }
    var sort: LibrarySort = .updated
    var ascending = false
    var favoritesOnly = false
    var hueFilter: Set<HueFamily> = []
    var tagFilter: String?
    var projectFilter: String?
    var collectionFilter: String?
    var dateFilter: LibraryDateFilter = .any
    var similarTo: UUID?
    var selection: Set<UUID> = []

    var isImporterPresented = false
    var pendingClipboardImport = false
    var pendingDeletion: [UUID] = []
    var renaming: UUID?
    var renameDraft = ""
    var exporting: PaletteDocument?

    /// Decoded documents keyed by id and invalidated by `updatedAt`.
    @ObservationIgnored private var cache: [UUID: (Date, PaletteDocument)] = [:]
    @ObservationIgnored private(set) var damaged: [UUID: String] = [:]

    var hasActiveFilters: Bool {
        favoritesOnly || !hueFilter.isEmpty || tagFilter != nil || projectFilter != nil || collectionFilter != nil || dateFilter != .any
    }

    func clearFilters() {
        favoritesOnly = false
        hueFilter = []
        tagFilter = nil
        projectFilter = nil
        collectionFilter = nil
        dateFilter = .any
    }

    func documents(from records: [StoredPalette]) -> [PaletteDocument] {
        var out: [PaletteDocument] = []
        var seen = Set<UUID>()
        for record in records {
            if let (stamp, doc) = cache[record.paletteID], stamp == record.updatedAt, doc.name == record.name,
               doc.isFavorite == record.isFavorite, doc.tags == record.tags, doc.project == record.project,
               doc.collection == record.collection, doc.notes == record.notes {
                out.append(doc)
            } else {
                do {
                    let doc = try record.document()
                    cache[record.paletteID] = (record.updatedAt, doc)
                    damaged[record.paletteID] = nil
                    out.append(doc)
                } catch {
                    damaged[record.paletteID] = error.localizedDescription
                }
            }
            seen.insert(record.paletteID)
        }
        cache = cache.filter { seen.contains($0.key) }
        return out
    }

    func filtered(_ docs: [PaletteDocument]) -> [PaletteDocument] {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        var result = docs.filter { doc in
            if favoritesOnly && !doc.isFavorite { return false }
            if let tagFilter, !doc.tags.contains(where: { $0.caseInsensitiveCompare(tagFilter) == .orderedSame }) { return false }
            if let projectFilter, doc.project != projectFilter { return false }
            if let collectionFilter, doc.collection != collectionFilter { return false }
            if !dateFilter.includes(doc.updatedAt) { return false }
            if !hueFilter.isEmpty && hueFilter.isDisjoint(with: PaletteSimilarity.hueFamilies(doc.colors)) { return false }
            if !query.isEmpty && !Self.matches(doc, query: query) { return false }
            return true
        }
        if let reference = similarTo, let ref = docs.first(where: { $0.id == reference }) {
            result = result.filter { $0.id != reference }
                .sorted { PaletteSimilarity.distance($0.colors, ref.colors) < PaletteSimilarity.distance($1.colors, ref.colors) }
            return result
        }
        result.sort { first, second in
            // Swapped, not negated: palettes that are equal must not each come before the other.
            let (a, b) = ascending ? (second, first) : (first, second)
            return switch sort {
            case .updated: a.updatedAt > b.updatedAt
            case .created: a.createdAt > b.createdAt
            case .name: a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case .colorCount: a.swatches.count > b.swatches.count
            }
        }
        return result
    }

    static func matches(_ doc: PaletteDocument, query: String) -> Bool {
        if doc.name.lowercased().contains(query) || doc.notes.lowercased().contains(query) { return true }
        if doc.tags.contains(where: { $0.lowercased().contains(query) }) { return true }
        if (doc.project ?? "").lowercased().contains(query) || (doc.collection ?? "").lowercased().contains(query) { return true }
        let hexQuery = query.hasPrefix("#") ? String(query.dropFirst()) : query
        return doc.swatches.contains { s in
            s.color.hex.lowercased().contains(hexQuery) || s.displayName.lowercased().contains(query)
                || (s.role?.displayName.lowercased().contains(query) ?? false)
        } || PaletteSimilarity.hueFamilies(doc.colors).contains { $0.rawValue == query }
    }
}
