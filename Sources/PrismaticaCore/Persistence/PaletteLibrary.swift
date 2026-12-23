import Foundation
import SwiftData
import ColorEngine
import os

/// Main-actor façade over the SwiftData store. Views read through `@Query`;
/// all writes go through here so identity, timestamps and saving stay
/// consistent.
@MainActor
public final class PaletteLibrary {
    public let context: ModelContext
    /// Held strongly: a ModelContext does not keep its container alive.
    private let container: ModelContainer
    private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "Library")

    public init(container: ModelContainer) {
        self.container = container
        self.context = container.mainContext
    }

    public func allRecords() throws -> [StoredPalette] {
        try context.fetch(FetchDescriptor<StoredPalette>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
    }

    public func record(for id: UUID) throws -> StoredPalette? {
        var descriptor = FetchDescriptor<StoredPalette>(predicate: #Predicate { $0.paletteID == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    public func document(for id: UUID) throws -> PaletteDocument? {
        try record(for: id)?.document()
    }

    /// Inserts or updates. Returns the stored document (with refreshed timestamps).
    @discardableResult
    public func save(_ document: PaletteDocument, touch: Bool = true) throws -> PaletteDocument {
        var doc = document
        if touch { doc.updatedAt = Date() }
        if let existing = try record(for: doc.id) {
            try existing.apply(doc)
        } else {
            context.insert(try StoredPalette(document: doc))
        }
        try context.save()
        logger.debug("Saved palette \(doc.id, privacy: .private)")
        return doc
    }

    /// Deletes palettes and returns their documents so callers can offer undo.
    @discardableResult
    public func delete(ids: [UUID]) throws -> [PaletteDocument] {
        var removed: [PaletteDocument] = []
        for id in ids {
            guard let record = try record(for: id) else { continue }
            do {
                removed.append(try record.document())
            } catch {
                // A damaged record can still be deleted; it just can't be restored by undo.
                logger.error("Deleting unreadable palette: \(error.localizedDescription, privacy: .public)")
            }
            context.delete(record)
        }
        try context.save()
        return removed
    }

    /// Re-inserts previously deleted documents (undo).
    public func restore(_ documents: [PaletteDocument]) throws {
        for doc in documents where try record(for: doc.id) == nil {
            context.insert(try StoredPalette(document: doc))
        }
        try context.save()
    }

    @discardableResult
    public func duplicate(id: UUID) throws -> PaletteDocument? {
        guard var doc = try document(for: id) else { return nil }
        doc.id = UUID()
        doc.name = "\(doc.name) Copy"
        doc.isSample = false
        doc.createdAt = Date()
        doc.swatches = doc.swatches.map { var s = $0; s.id = UUID(); return s }
        return try save(doc)
    }

    public func update(id: UUID, _ change: (inout PaletteDocument) -> Void) throws {
        guard var doc = try document(for: id) else { return }
        change(&doc)
        try save(doc)
    }

    // MARK: Vocabulary for pickers

    public func allTags() throws -> [String] {
        Array(Set(try allRecords().flatMap(\.tags))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func allProjects() throws -> [String] {
        Array(Set(try allRecords().compactMap(\.project).filter { !$0.isEmpty })).sorted()
    }

    public func allCollections() throws -> [String] {
        Array(Set(try allRecords().compactMap(\.collection).filter { !$0.isEmpty })).sorted()
    }

    // MARK: Samples

    public static let didSeedSamplesKey = "PrismaticaDidSeedSamples"

    /// Adds the sample set once per installation; deleted samples stay deleted.
    public func seedSamplesIfNeeded(defaults: UserDefaults = .standard) throws {
        guard !defaults.bool(forKey: Self.didSeedSamplesKey) else { return }
        for sample in SamplePalettes.all where try record(for: sample.id) == nil {
            context.insert(try StoredPalette(document: sample))
        }
        try context.save()
        defaults.set(true, forKey: Self.didSeedSamplesKey)
    }

    /// Restores any missing samples (Settings › Restore Samples).
    public func restoreSamples() throws {
        for sample in SamplePalettes.all where try record(for: sample.id) == nil {
            context.insert(try StoredPalette(document: sample))
        }
        try context.save()
    }
}
