import Foundation
import SwiftData
import ColorEngine

/// Versioned SwiftData schema for the local palette library.
///
/// Design notes:
/// - Only stable user data is stored. Derived values (names from the color
///   dictionary, analysis, thumbnails) are recomputed.
/// - Swatches are stored as a versioned JSON payload rather than as related
///   entities: palettes are always loaded whole, ordering must be exact, and
///   the payload can evolve with explicit `payloadVersion` handling.
/// - No `.unique` constraints and every attribute has a default, which keeps
///   the model compatible with CloudKit-backed containers should optional
///   sync be added later. Identity is enforced by `PaletteLibrary`.
public enum LibrarySchemaV1: VersionedSchema {
    public static let versionIdentifier = Schema.Version(1, 0, 0)
    public static var models: [any PersistentModel.Type] { [StoredPalette.self] }

    @Model
    public final class StoredPalette {
        public var paletteID: UUID = UUID()
        public var name: String = "Untitled Palette"
        public var notes: String = ""
        public var tags: [String] = []
        public var isFavorite: Bool = false
        public var project: String?
        public var collection: String?
        public var createdAt: Date = Date()
        public var updatedAt: Date = Date()
        public var isSample: Bool = false
        public var payloadVersion: Int = PalettePayload.currentVersion
        public var payload: Data = Data()

        public init(document: PaletteDocument) throws {
            paletteID = document.id
            try apply(document)
        }

        /// Copies a document's fields into this record.
        public func apply(_ document: PaletteDocument) throws {
            name = document.name
            notes = document.notes
            tags = document.tags
            isFavorite = document.isFavorite
            project = document.project
            collection = document.collection
            createdAt = document.createdAt
            updatedAt = document.updatedAt
            isSample = document.isSample
            payloadVersion = PalettePayload.currentVersion
            payload = try PalettePayload.encode(swatches: document.swatches, source: document.source)
        }

        /// Reconstructs the value-type document.
        public func document() throws -> PaletteDocument {
            let decoded = try PalettePayload.decode(payload, version: payloadVersion)
            return PaletteDocument(id: paletteID, name: name, notes: notes, tags: tags, swatches: decoded.swatches,
                                   isFavorite: isFavorite, project: project, collection: collection,
                                   createdAt: createdAt, updatedAt: updatedAt, isSample: isSample,
                                   source: decoded.source)
        }
    }
}

public typealias StoredPalette = LibrarySchemaV1.StoredPalette

/// Migration plan. Version 1 is the first shipped schema; future versions add
/// a `VersionedSchema` and a `MigrationStage` here.
public enum LibraryMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [LibrarySchemaV1.self] }
    public static var stages: [MigrationStage] { [] }
}

/// The swatch payload stored inside `StoredPalette`.
public struct PalettePayload: Codable, Sendable {
    public static let currentVersion = 1

    public var swatches: [Swatch]
    public var source: PaletteSource

    public enum PayloadError: LocalizedError {
        case unsupportedVersion(Int)
        case corrupt(String)

        public var errorDescription: String? {
            switch self {
            case .unsupportedVersion(let v): "This palette was saved by a newer version of Prismatica (format \(v))."
            case .corrupt(let detail): "This palette’s stored colors could not be read (\(detail))."
            }
        }
    }

    public static func encode(swatches: [Swatch], source: PaletteSource) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(PalettePayload(swatches: swatches, source: source))
    }

    public static func decode(_ data: Data, version: Int) throws -> PalettePayload {
        guard version <= currentVersion else { throw PayloadError.unsupportedVersion(version) }
        do {
            return try JSONDecoder().decode(PalettePayload.self, from: data)
        } catch {
            throw PayloadError.corrupt(error.localizedDescription)
        }
    }
}

/// Creates the on-disk container in Application Support/Prismatica.
public enum LibraryContainerFactory {
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: LibrarySchemaV1.self)
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration("PrismaticaLibrary", schema: schema, isStoredInMemoryOnly: true)
        } else {
            let directory = try storeDirectory()
            configuration = ModelConfiguration("PrismaticaLibrary", schema: schema,
                                               url: directory.appending(path: "Library.store"),
                                               cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, migrationPlan: LibraryMigrationPlan.self, configurations: [configuration])
    }

    public static func storeDirectory() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let dir = base.appending(path: AppIdentity.storageFolderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

/// Centralized product identity so the name can change in one place.
public enum AppIdentity {
    public static let productName = "Prismatica"
    public static let bundleIdentifier = "com.macloving.prismatica"
    public static let storageFolderName = "Prismatica"
    public static let urlScheme = "prismatica"
}
