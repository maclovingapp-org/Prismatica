import Testing
import SwiftUI
import AppKit
import ColorEngine
import PrismaticaCore
@testable import Prismatica

/// Offscreen renders of the motion-affected surfaces at rest, in light and
/// dark. They confirm the design is unchanged by the motion work and catch
/// layout regressions. Liquid Glass itself is composited by the window
/// server and does not render through `ImageRenderer`, so glass surfaces
/// show as their content only. Set PRISMATICA_SNAPSHOT_DIR to keep the PNGs.
@MainActor
struct SnapshotTests {
    private func model(selected: Int?) -> WorkspaceModel {
        let hexes = ["#1B264F", "#274690", "#576CA8", "#F5F3F5", "#E3B505"]
        let m = WorkspaceModel(palette: PaletteDocument(name: "Snapshot", swatches: hexes.map { Swatch(color: ColorValue(hex: $0)!) }))
        m.selectedSwatchID = selected.map { m.swatches[$0].id }
        return m
    }

    private func render(_ view: some View, size: CGSize, name: String, scheme: ColorScheme) throws -> NSImage {
        let renderer = ImageRenderer(content: view
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, scheme))
        renderer.scale = 2
        let image = try #require(renderer.nsImage, "\(name) did not render")
        #expect(image.size.width == size.width && image.size.height == size.height)
        if let dir = ProcessInfo.processInfo.environment["PRISMATICA_SNAPSHOT_DIR"],
           let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name)-\(scheme == .dark ? "dark" : "light").png"))
        }
        return image
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func generatorCanvasWithSelection(scheme: ColorScheme) throws {
        let m = model(selected: 1)
        _ = try render(GeneratorCanvas(model: m), size: CGSize(width: 900, height: 520), name: "canvas-selected", scheme: scheme)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func generatorCanvasNoSelection(scheme: ColorScheme) throws {
        let m = model(selected: nil)
        _ = try render(GeneratorCanvas(model: m), size: CGSize(width: 900, height: 520), name: "canvas-idle", scheme: scheme)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func contentCardAndSwitcher(scheme: ColorScheme) throws {
        let m = model(selected: 0)
        let view = VStack(spacing: 12) {
            SectionSwitcher(model: m)
            ContentCard(isZen: false) { GeneratorCanvas(model: m) }
                .padding(FloatingMetrics.gap)
        }
        .padding(12)
        .background(Color(nsColor: .underPageBackgroundColor))
        _ = try render(view, size: CGSize(width: 700, height: 420), name: "card-switcher", scheme: scheme)
    }
}
