import Foundation
import CoreGraphics
import ColorEngine
import PrismaticaCore
import os

nonisolated let appLog = Logger(subsystem: AppIdentity.bundleIdentifier, category: "App")

/// Runs palette generation off the main actor. The engine polls
/// `Task.isCancelled`, so superseded requests stop early.
nonisolated enum GenerationService {
    @concurrent
    static func generate(_ request: GenerationRequest) async throws -> GenerationResult {
        try PaletteGenerator.shared.generate(request, isCancelled: { Task.isCancelled })
    }

    /// Builds the max-chroma lookup tables before the first Space press.
    @concurrent
    static func warmUp() async {
        GamutBoundary.warmUp()
        _ = try? PaletteGenerator.shared.generate(GenerationRequest(seed: 1))
    }
}

extension PaletteGenerator {
    nonisolated static let shared = PaletteGenerator()
}

/// Image decoding + sampling + clustering, off the main actor.
nonisolated enum ExtractionService {
    struct Output: Sendable {
        let result: ExtractionResult
        let sampleCount: Int
    }

    @concurrent
    static func extract(image: LoadedImage, sampling: ImageSamplingOptions, options: ExtractionOptions,
                        pinned: [ColorValue], excluded: [ColorValue]) async throws -> Output {
        let samples = try ImageSampler.samples(from: image.displayImage, options: sampling, isCancelled: { Task.isCancelled })
        try Task.checkCancellation()
        let result = try ColorExtractor.extract(samples: samples, options: options, pinned: pinned, excluded: excluded,
                                                isCancelled: { Task.isCancelled })
        return Output(result: result, sampleCount: samples.count)
    }

    @concurrent
    static func load(url: URL) async throws -> LoadedImage {
        try ImageSampler.load(url: url)
    }

    @concurrent
    static func load(data: Data, name: String) async throws -> LoadedImage {
        try ImageSampler.load(data: data, name: name)
    }
}

/// Rendering exports can be slow for large PNG/PDF sheets.
nonisolated enum ExportService {
    @concurrent
    static func export(_ palette: PaletteDocument, format: ExportFormat, options: ExportOptions) async throws -> ExportArtifact {
        try PaletteExporter.export(palette, format: format, options: options)
    }
}
