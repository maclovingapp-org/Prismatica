import MaclovingOnboarding
import SwiftUI
import ColorEngine
import PrismaticaCore

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Appearance", systemImage: "paintbrush") { AppearanceSettings() }
            Tab("Generator", systemImage: "sparkles") { GeneratorDefaultsSettings() }
            Tab("Export", systemImage: "square.and.arrow.up") { ExportSettings() }
            Tab("Accessibility", systemImage: "accessibility") { AccessibilitySettings() }
        }
        .scenePadding()
        .frame(width: 540)
    }
}

private struct GeneralSettings: View {
    @Environment(AppServices.self) private var services
    @AppStorage(PreferenceKey.defaultPaletteSize) private var defaultSize = GenerationRequest.defaultSize
    @AppStorage(PreferenceKey.confirmLibraryDelete) private var confirmDelete = true
    @AppStorage(PreferenceKey.useOnDeviceModel) private var useOnDeviceModel = true
    @State private var message: String?

    var body: some View {
        Form {
            Stepper(value: $defaultSize, in: GenerationRequest.minimumSize...GenerationRequest.maximumSize) {
                LabeledContent("New palettes start with", value: "\(defaultSize) colors")
            }
            Toggle("Ask before deleting library palettes", isOn: $confirmDelete)
            Toggle("Use Apple’s on-device model for “Describe a palette”", isOn: $useOnDeviceModel)
            Text(DescribeService.isOnDeviceModelAvailable
                 ? "The on-device model is available. Nothing is sent off this Mac; the offline keyword map is always used too."
                 : "The on-device model isn’t available on this Mac right now; Prismatica uses its offline keyword map.")
                .font(.caption).foregroundStyle(.secondary)
            Section("Help") {
                Button(MaclovingOnboarding.welcomeTitle) { PrismaticaOnboarding.show() }
                Button("Restore Sample Palettes") {
                    do {
                        try services.library.restoreSamples()
                        message = "Sample palettes restored."
                    } catch {
                        message = error.localizedDescription
                    }
                }
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            }
            Section("Privacy") {
                Text("Prismatica works entirely offline. It has no accounts, analytics or network access; your library is stored in ~/Library/Application Support/\(AppIdentity.storageFolderName).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct AppearanceSettings: View {
    @AppStorage(PreferenceKey.secondaryLabel) private var secondaryLabel: SwatchLabel = .name
    @AppStorage(PreferenceKey.showColorNamesInLibrary) private var showNames = true

    var body: some View {
        Form {
            Picker("Second line on swatches", selection: $secondaryLabel) {
                ForEach(SwatchLabel.allCases) { Text($0.displayName).tag($0) }
            }
            Text("The first line always shows the HEX code, which copies when clicked.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Show color names in library search results", isOn: $showNames)
            Text("Prismatica follows the system appearance, accent color and Liquid Glass settings.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

private struct GeneratorDefaultsSettings: View {
    @AppStorage(PreferenceKey.defaultStyle) private var style: StyleProfile = .balanced
    @AppStorage(PreferenceKey.defaultHarmony) private var harmony: HarmonyMethod = .automatic
    @AppStorage(PreferenceKey.wideGamut) private var wideGamut = false
    @AppStorage(PreferenceKey.semanticByDefault) private var semantic = false

    var body: some View {
        Form {
            Picker("Default style", selection: $style) {
                ForEach(StyleProfile.allCases) { Text($0.displayName).tag($0) }
            }
            Picker("Default harmony", selection: $harmony) {
                ForEach(HarmonyMethod.allCases) { Text($0.displayName).tag($0) }
            }
            Toggle("Allow Display P3 colors by default", isOn: $wideGamut)
            Toggle("Semantic roles by default", isOn: $semantic)
            Button("Apply to New Windows") {
                var settings = GeneratorSettings()
                settings.style = style
                settings.harmony = harmony
                settings.wideGamut = wideGamut
                settings.semanticMode = semantic
                settings.save()
            }
            Text("Each window keeps its own generator settings; these defaults seed new windows.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

private struct ExportSettings: View {
    @AppStorage(PreferenceKey.exportFormat) private var format: ExportFormat = .cssVariables
    @AppStorage(PreferenceKey.exportIncludeNames) private var includeNames = true
    @AppStorage(PreferenceKey.exportIncludeValues) private var includeValues = true
    @AppStorage(PreferenceKey.exportColorSpace) private var colorSpace: RGBSpace = .sRGB
    @AppStorage(PreferenceKey.exportIncludeAccessibility) private var includeAccessibility = false
    @AppStorage(PreferenceKey.copyFormat) private var copyFormat: ColorFormat = .hex

    var body: some View {
        Form {
            Picker("Default export format", selection: $format) {
                ForEach(ExportFormat.allCases) { Text($0.displayName).tag($0) }
            }
            Picker("Default color space", selection: $colorSpace) {
                Text("sRGB (portable)").tag(RGBSpace.sRGB)
                Text("Display P3").tag(RGBSpace.displayP3)
            }
            Toggle("Include names", isOn: $includeNames)
            Toggle("Include values", isOn: $includeValues)
            Toggle("Include accessibility summary in sheets", isOn: $includeAccessibility)
            Picker("Clicking a swatch code copies", selection: $copyFormat) {
                ForEach(ColorFormat.allCases) { Text($0.displayName).tag($0) }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AccessibilitySettings: View {
    @AppStorage(PreferenceKey.textContrast) private var textContrast: Contrast.Threshold = .aaNormal

    var body: some View {
        Form {
            Picker("Default text contrast target", selection: $textContrast) {
                ForEach(Contrast.Threshold.allCases) { Text("\($0.shortLabel) — \($0.explanation)").tag($0) }
            }
            Text("Used by semantic generation and the Contrast lab. WCAG contrast is necessary but not sufficient for accessibility.")
                .font(.caption).foregroundStyle(.secondary)
            Section("System settings Prismatica follows") {
                Label("Reduce Motion — palette changes swap instantly", systemImage: "figure.walk.motion")
                Label("Reduce Transparency — Liquid Glass uses solid fallbacks", systemImage: "square.on.square.dashed")
                Label("Increase Contrast — system controls gain stronger borders", systemImage: "circle.lefthalf.filled")
                Label("Full Keyboard Access and VoiceOver — every action has a label and a keyboard path", systemImage: "keyboard")
            }
            .font(.callout)
        }
        .formStyle(.grouped)
    }
}
