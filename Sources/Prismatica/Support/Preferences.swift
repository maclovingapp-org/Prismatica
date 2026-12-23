import SwiftUI
import ColorEngine
import PrismaticaCore

/// UserDefaults keys shared by `@AppStorage` and non-view code.
enum PreferenceKey {
    static let secondaryLabel = "swatchSecondaryLabel"
    static let primaryLabel = "swatchPrimaryLabel"
    static let defaultPaletteSize = "defaultPaletteSize"
    static let defaultStyle = "defaultStyle"
    static let defaultHarmony = "defaultHarmony"
    static let wideGamut = "allowWideGamut"
    static let semanticByDefault = "semanticByDefault"
    static let textContrast = "textContrastThreshold"
    static let didShowOnboarding = "didShowOnboarding"
    static let useOnDeviceModel = "useOnDeviceModel"
    static let exportFormat = "defaultExportFormat"
    static let exportIncludeNames = "exportIncludeNames"
    static let exportIncludeValues = "exportIncludeValues"
    static let exportColorSpace = "exportColorSpace"
    static let exportIncludeAccessibility = "exportIncludeAccessibility"
    static let copyFormat = "copyFormat"
    static let showColorNamesInLibrary = "showColorNamesInLibrary"
    static let animateGeneration = "animateGeneration"
    static let showHistoryStrip = "showHistoryStrip"
    static let cvdSeverity = "cvdSeverity"
    static let confirmLibraryDelete = "confirmLibraryDelete"
    static let generatorSettings = "generatorSettingsV1"
    static let libraryViewMode = "libraryViewMode"
}

/// What the second line on each swatch shows.
enum SwatchLabel: String, CaseIterable, Identifiable {
    case name, hex, rgb, hsl, oklch, role, none

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .name: "Name"
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .oklch: "OKLCH"
        case .role: "Semantic Role"
        case .none: "None"
        }
    }

    func text(for swatch: Swatch) -> String? {
        switch self {
        case .name: swatch.displayName
        case .hex: swatch.color.hex
        case .rgb: ColorFormatter.compact(swatch.color, format: .rgb)
        case .hsl: ColorFormatter.compact(swatch.color, format: .hsl)
        case .oklch: ColorFormatter.compact(swatch.color, format: .oklch)
        case .role: swatch.role?.displayName ?? "No role"
        case .none: nil
        }
    }
}

/// Generator configuration that travels with a window and seeds new windows.
struct GeneratorSettings: Codable, Hashable {
    var harmony: HarmonyMethod = .automatic
    var customHarmony = CustomHarmony()
    var style: StyleProfile = .balanced
    var preferences = GenerationPreferences()
    var wideGamut = false
    var semanticMode = false
    var semanticTheme: SemanticTheme = .automatic
    var textContrast: Contrast.Threshold = .aaNormal

    var gamut: RGBSpace { wideGamut ? .displayP3 : .sRGB }

    static func load(from defaults: UserDefaults = .standard) -> GeneratorSettings {
        if let data = defaults.data(forKey: PreferenceKey.generatorSettings),
           let decoded = try? JSONDecoder().decode(GeneratorSettings.self, from: data) {
            return decoded
        }
        var settings = GeneratorSettings()
        if let raw = defaults.string(forKey: PreferenceKey.defaultStyle), let style = StyleProfile(rawValue: raw) { settings.style = style }
        if let raw = defaults.string(forKey: PreferenceKey.defaultHarmony), let h = HarmonyMethod(rawValue: raw) { settings.harmony = h }
        settings.wideGamut = defaults.bool(forKey: PreferenceKey.wideGamut)
        settings.semanticMode = defaults.bool(forKey: PreferenceKey.semanticByDefault)
        if let raw = defaults.string(forKey: PreferenceKey.textContrast), let t = Contrast.Threshold(rawValue: raw) { settings.textContrast = t }
        return settings
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: PreferenceKey.generatorSettings)
        }
    }
}
