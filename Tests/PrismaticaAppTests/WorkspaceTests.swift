import Foundation
import Testing
import ColorEngine
import PrismaticaCore
@testable import Prismatica

@MainActor
struct WorkspaceTests {
    private func model() -> WorkspaceModel {
        let hexes = ["#1B264F", "#274690", "#576CA8", "#F5F3F5", "#E3B505"]
        return WorkspaceModel(palette: PaletteDocument(name: "Test", swatches: hexes.map { Swatch(color: ColorValue(hex: $0)!) }))
    }

    /// New colors are made in the background. Colors added by hand meanwhile used to end the app.
    @Test func addingColorsWhileTheSizeChanges() async throws {
        let m = model()
        m.setPaletteSize(6)
        m.duplicateSwatch()
        m.duplicateSwatch()
        #expect(m.count == 7)
        try await Task.sleep(for: .milliseconds(500))
        #expect(m.count == 7)
        m.generate()
        m.setPaletteSize(9)
        #expect(!m.isGenerating)
        for _ in 0..<100 where m.count != 9 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(m.count == 9)
    }

    @Test func equalPalettesKeepTheirOrderInBothDirections() {
        let state = LibraryState()
        state.sort = .name
        let docs = (0..<40).map { PaletteDocument(name: "Same", colors: [.white, .black], source: .imported(format: "\($0)")) }
        state.ascending = false
        #expect(state.filtered(docs).map(\.id) == docs.map(\.id))
        state.ascending = true
        #expect(state.filtered(docs).map(\.id) == docs.map(\.id))
    }

    @Test func searchingALargeLibraryIsQuick() {
        let state = LibraryState()
        let docs = (0..<500).map { index in
            PaletteDocument(name: "Palette \(index)", colors: (0..<8).map { ColorValue(r8: index % 256, g8: $0 * 30, b8: index * 7 % 256) }, source: .imported(format: "x"))
        }
        state.searchText = "seafoam"
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        _ = state.filtered(docs)
        print("PERF search 500 palettes: \((clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1_000_000) ms")
    }
}
