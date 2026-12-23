import Foundation
import ColorEngine
import PrismaticaCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Turns a free-text description into engine constraints.
///
/// The deterministic keyword parser (`PaletteDescriptionParser`) always runs.
/// When enabled in Settings and Apple's on-device model is available, the
/// on-device model is asked for the same structured fields and fills in what
/// the keyword table could not understand. Only `SystemLanguageModel.default`
/// (on-device) is used — never a server model — and any failure silently
/// falls back to the offline result.
enum DescribeService {
    struct Interpretation: Sendable {
        var intent: PaletteIntent
        var usedOnDeviceModel: Bool
    }

    static var isOnDeviceModelAvailable: Bool {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    static func interpret(_ text: String, allowModel: Bool) async -> Interpretation {
        let offline = PaletteDescriptionParser.parse(text)
        #if canImport(FoundationModels)
        if allowModel, isOnDeviceModelAvailable {
            do {
                let modelIntent = try await OnDeviceInterpreter.interpret(text)
                return Interpretation(intent: merge(offline: offline, model: modelIntent), usedOnDeviceModel: true)
            } catch {
                appLog.info("On-device model unavailable for this request; using keyword parser.")
            }
        }
        #endif
        return Interpretation(intent: offline, usedOnDeviceModel: false)
    }

    /// Keyword matches are explicit and documented, so they win; the model
    /// fills gaps and contributes key colors.
    static func merge(offline: PaletteIntent, model: PaletteIntent) -> PaletteIntent {
        var out = offline
        out.style = offline.style ?? model.style
        out.harmony = offline.harmony ?? model.harmony
        out.temperature = offline.temperature ?? model.temperature
        out.chroma = offline.chroma ?? model.chroma
        out.contrast = offline.contrast ?? model.contrast
        if out.seedColors.count < 2 {
            out.seedColors = Array((offline.seedColors + model.seedColors).prefix(5))
        }
        out.matchedConcepts = offline.matchedConcepts + ["On-device interpretation"]
        return out
    }
}

#if canImport(FoundationModels)
@Generable
nonisolated struct GeneratedPaletteIntent {
    @Guide(description: "Overall style profile", .anyOf(StyleProfile.allCases.map(\.rawValue)))
    var style: String
    @Guide(description: "Hue relationship", .anyOf(HarmonyMethod.allCases.filter { $0 != .custom }.map(\.rawValue)))
    var harmony: String
    @Guide(description: "Color temperature from -1 (cool) to 1 (warm)", .range(-1.0...1.0))
    var temperature: Double
    @Guide(description: "Saturation tendency from -1 (soft, muted) to 1 (intense)", .range(-1.0...1.0))
    var chroma: Double
    @Guide(description: "Lightness contrast from 0 (gentle) to 1 (dramatic)", .range(0.0...1.0))
    var contrast: Double
    @Guide(description: "Two to four representative colors as #RRGGBB hex codes", .count(2...4))
    var keyColors: [String]
}

enum OnDeviceInterpreter {
    static func interpret(_ text: String) async throws -> PaletteIntent {
        let session = LanguageModelSession(model: .default, instructions: """
            You translate short descriptions of color palettes into structured design parameters. \
            Choose values that a professional designer would associate with the description.
            """)
        let response = try await session.respond(to: "Palette description: \(text)", generating: GeneratedPaletteIntent.self)
        let g = response.content
        var intent = PaletteIntent()
        intent.style = StyleProfile(rawValue: g.style)
        intent.harmony = HarmonyMethod(rawValue: g.harmony)
        intent.temperature = ColorMath.clamp(g.temperature, -1, 1)
        intent.chroma = ColorMath.clamp(g.chroma, -1, 1)
        intent.contrast = ColorMath.clamp01(g.contrast)
        intent.seedColors = g.keyColors.compactMap { ColorValue(hex: $0) }.map { GamutMapper.strictlyReduceChroma($0, to: .sRGB) }
        return intent
    }
}
#endif
