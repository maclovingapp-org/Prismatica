import Foundation
import Testing
import SwiftData
import ColorEngine
@testable import PrismaticaCore

@Suite("Library persistence")
@MainActor
struct PersistenceTests {
    func makeLibrary() throws -> PaletteLibrary {
        PaletteLibrary(container: try LibraryContainerFactory.makeContainer(inMemory: true))
    }

    @Test("Save, reload and update preserve every field and swatch order")
    func roundTrip() throws {
        let library = try makeLibrary()
        var doc = TestPalettes.coastal
        doc.tags = ["coastal", "warm"]
        doc.notes = "Evening harbor"
        doc.project = "Brand"
        doc.collection = "Explorations"
        doc.isFavorite = true
        doc.swatches[1].isLocked = true
        try library.save(doc)
        let loaded = try #require(try library.document(for: doc.id))
        #expect(loaded.swatches == doc.swatches)
        #expect(loaded.name == doc.name && loaded.tags == doc.tags && loaded.notes == doc.notes)
        #expect(loaded.project == "Brand" && loaded.collection == "Explorations" && loaded.isFavorite)

        try library.update(id: doc.id) { $0.name = "Renamed"; $0.swatches.reverse() }
        let updated = try #require(try library.document(for: doc.id))
        #expect(updated.name == "Renamed")
        #expect(updated.swatches.map(\.color.hex) == doc.swatches.reversed().map(\.color.hex))
        #expect(try library.allRecords().count == 1)
    }

    @Test("Wide-gamut colors survive storage without sRGB clipping")
    func wideGamut() throws {
        let library = try makeLibrary()
        try library.save(TestPalettes.wide)
        let loaded = try #require(try library.document(for: TestPalettes.wide.id))
        #expect(loaded.swatches[0].color == TestPalettes.wide.swatches[0].color)
        #expect(!loaded.swatches[0].color.isInGamut(.sRGB))
    }

    @Test("Delete returns the documents and restore brings them back")
    func deleteAndRestore() throws {
        let library = try makeLibrary()
        let a = try library.save(TestPalettes.coastal)
        let b = try library.save(PaletteDocument(name: "Second", colors: [.white, .black]))
        let removed = try library.delete(ids: [a.id, b.id])
        #expect(removed.count == 2)
        #expect(try library.allRecords().isEmpty)
        try library.restore(removed)
        #expect(try library.allRecords().count == 2)
        #expect(try library.document(for: a.id)?.swatches == a.swatches)
    }

    @Test("Duplicate creates an independent copy")
    func duplicate() throws {
        let library = try makeLibrary()
        let original = try library.save(TestPalettes.coastal)
        let copy = try #require(try library.duplicate(id: original.id))
        #expect(copy.id != original.id)
        #expect(copy.name.hasSuffix("Copy"))
        #expect(copy.colors == original.colors)
        #expect(Set(copy.swatches.map(\.id)).isDisjoint(with: original.swatches.map(\.id)))
    }

    @Test("Samples seed once and stay deleted until restored")
    func samples() throws {
        let library = try makeLibrary()
        let defaults = try #require(UserDefaults(suiteName: "PrismaticaTests-\(UUID().uuidString)"))
        try library.seedSamplesIfNeeded(defaults: defaults)
        #expect(try library.allRecords().count == SamplePalettes.all.count)
        #expect(try library.allRecords().allSatisfy(\.isSample))
        try library.delete(ids: SamplePalettes.all.map(\.id))
        try library.seedSamplesIfNeeded(defaults: defaults)
        #expect(try library.allRecords().isEmpty, "samples must not reappear after deletion")
        try library.restoreSamples()
        #expect(try library.allRecords().count == SamplePalettes.all.count)
    }

    @Test("Vocabulary lists are unique and sorted")
    func vocabulary() throws {
        let library = try makeLibrary()
        for (i, project) in ["Zeta", "Alpha", "Zeta"].enumerated() {
            var d = PaletteDocument(name: "P\(i)", colors: [.white, .black])
            d.project = project
            d.tags = ["b", "A", "b"]
            try library.save(d)
        }
        #expect(try library.allProjects() == ["Alpha", "Zeta"])
        #expect(try library.allTags() == ["A", "b"])
    }

    @Test("Payloads from a newer format version are rejected with a clear error")
    func futurePayload() throws {
        let record = try StoredPalette(document: TestPalettes.coastal)
        record.payloadVersion = PalettePayload.currentVersion + 1
        #expect(throws: PalettePayload.PayloadError.self) { _ = try record.document() }
        record.payloadVersion = PalettePayload.currentVersion
        record.payload = Data("{broken".utf8)
        #expect(throws: PalettePayload.PayloadError.self) { _ = try record.document() }
    }
}
