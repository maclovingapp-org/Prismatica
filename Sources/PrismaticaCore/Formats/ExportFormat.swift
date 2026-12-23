import Foundation
import ColorEngine

/// Groups export formats in the export UI.
public enum ExportCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case text, code, image, swatchFile

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .text: "Text"
        case .code: "Code"
        case .image: "Images"
        case .swatchFile: "Swatch Files"
        }
    }

    public var formats: [ExportFormat] { ExportFormat.allCases.filter { $0.category == self } }
}

/// Every representation a palette can be exported as.
public enum ExportFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case shareURL, hexList, rgbList, hslList, oklchList
    case cssVariables, cssClasses, cssOKLCH, swiftCode, jsonTokens, tailwind
    case svg, png, pdf
    case gpl, ase

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .shareURL: "Link"
        case .hexList: "HEX List"
        case .rgbList: "RGB List"
        case .hslList: "HSL List"
        case .oklchList: "OKLCH List"
        case .cssVariables: "CSS Variables"
        case .cssClasses: "CSS Utility Classes"
        case .cssOKLCH: "CSS OKLCH + Fallback"
        case .swiftCode: "Swift (Color / NSColor)"
        case .jsonTokens: "JSON Design Tokens"
        case .tailwind: "Tailwind Config"
        case .svg: "SVG Swatch Strip"
        case .png: "PNG Palette Sheet"
        case .pdf: "PDF Palette Sheet"
        case .gpl: "GIMP Palette (GPL)"
        case .ase: "Adobe Swatch (ASE)"
        }
    }

    public var fileExtension: String {
        switch self {
        case .shareURL, .hexList, .rgbList, .hslList, .oklchList: "txt"
        case .cssVariables, .cssClasses, .cssOKLCH: "css"
        case .swiftCode: "swift"
        case .jsonTokens: "json"
        case .tailwind: "js"
        case .svg: "svg"
        case .png: "png"
        case .pdf: "pdf"
        case .gpl: "gpl"
        case .ase: "ase"
        }
    }

    public var utTypeIdentifier: String {
        switch self {
        case .shareURL: "public.url"
        case .hexList, .rgbList, .hslList, .oklchList, .gpl: "public.plain-text"
        case .cssVariables, .cssClasses, .cssOKLCH: "public.css"
        case .swiftCode: "public.swift-source"
        case .jsonTokens: "public.json"
        case .tailwind: "com.netscape.javascript-source"
        case .svg: "public.svg-image"
        case .png: "public.png"
        case .pdf: "com.adobe.pdf"
        case .ase: "com.adobe.ase"
        }
    }

    /// Whether the artifact is UTF-8 text (and `ExportArtifact.text` is set).
    public var isText: Bool {
        switch self {
        case .png, .pdf, .ase: false
        default: true
        }
    }

    public var isImage: Bool {
        switch self {
        case .svg, .png, .pdf: true
        default: false
        }
    }

    /// SF Symbol shown next to the format in the export list.
    public var symbolName: String {
        switch self {
        case .shareURL: "link"
        case .hexList: "number"
        case .rgbList: "slider.horizontal.3"
        case .hslList: "circle.lefthalf.filled"
        case .oklchList: "circle.hexagongrid"
        case .cssVariables: "curlybraces"
        case .cssClasses: "chevron.left.forwardslash.chevron.right"
        case .cssOKLCH: "paintpalette"
        case .swiftCode: "swift"
        case .jsonTokens: "curlybraces.square"
        case .tailwind: "wind"
        case .svg: "photo"
        case .png: "photo.on.rectangle"
        case .pdf: "doc.richtext"
        case .gpl: "square.grid.3x3"
        case .ase: "swatchpalette"
        }
    }

    public var category: ExportCategory {
        switch self {
        case .shareURL, .hexList, .rgbList, .hslList, .oklchList: .text
        case .cssVariables, .cssClasses, .cssOKLCH, .swiftCode, .jsonTokens, .tailwind: .code
        case .svg, .png, .pdf: .image
        case .gpl, .ase: .swatchFile
        }
    }

    /// Whether the format can carry Display P3 values. Formats that cannot
    /// always export gamut-mapped sRGB and say so in their header.
    public var supportsDisplayP3: Bool {
        switch self {
        case .cssVariables, .cssClasses, .cssOKLCH, .swiftCode, .jsonTokens, .tailwind, .svg, .png, .pdf, .oklchList: true
        case .shareURL, .hexList, .rgbList, .hslList, .gpl, .ase: false
        }
    }
}

public enum ExportOrientation: String, CaseIterable, Codable, Sendable, Identifiable {
    case horizontal, vertical

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .horizontal: "Horizontal"
        case .vertical: "Vertical"
        }
    }
}

public struct ExportOptions: Codable, Hashable, Sendable {
    public var includeNames = true
    public var includeValues = true
    public var orientation: ExportOrientation = .horizontal
    /// Points (PDF) or points before `imageScale` (PNG); also the SVG size.
    public var width = 1600
    public var height = 900
    /// Adds contrast and color-vision summaries to sheets, SVG and JSON.
    public var includeAccessibility = false
    /// `.displayP3` keeps wide-gamut values where the format can represent them.
    public var colorSpace: RGBSpace = .sRGB
    public var tokenPrefix = "color"
    /// Value label format on sheets and SVG.
    public var valueFormat: ColorFormat = .hex
    /// PNG pixel scale (clamped to 1…4).
    public var imageScale = 2

    public init() {}
}

/// The result of an export: bytes to write or copy, plus metadata for the
/// save panel and pasteboard.
public struct ExportArtifact: Sendable {
    public let data: Data
    /// The same content as a string for text formats; nil for binary formats.
    public let text: String?
    public let fileExtension: String
    public let utTypeIdentifier: String
    public let suggestedFilename: String

    public init(data: Data, text: String?, fileExtension: String, utTypeIdentifier: String, suggestedFilename: String) {
        self.data = data
        self.text = text
        self.fileExtension = fileExtension
        self.utTypeIdentifier = utTypeIdentifier
        self.suggestedFilename = suggestedFilename
    }
}

public enum ExportError: LocalizedError, Equatable {
    case emptyPalette
    case invalidSize(width: Int, height: Int)
    case renderingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPalette: "This palette has no colors to export."
        case let .invalidSize(width, height): "\(width) × \(height) isn’t a size Prismatica can render."
        case .renderingFailed(let detail): "The export couldn’t be rendered: \(detail)"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .emptyPalette: "Add at least one color, then export again."
        case .invalidSize: "Choose a width and height between 16 and 8192."
        case .renderingFailed: "Try a smaller size or a different format."
        }
    }
}

public enum PaletteExporter {
    public static func export(_ palette: PaletteDocument, format: ExportFormat, options: ExportOptions) throws -> ExportArtifact {
        guard !palette.swatches.isEmpty else { throw ExportError.emptyPalette }
        let context = ExportContext(palette: palette, format: format, options: options)
        let filename = format == .tailwind ? "\(palette.slug).tailwind.config.js" : "\(palette.slug).\(format.fileExtension)"

        func text(_ string: String) -> ExportArtifact {
            ExportArtifact(data: Data(string.utf8), text: string, fileExtension: format.fileExtension,
                           utTypeIdentifier: format.utTypeIdentifier, suggestedFilename: filename)
        }
        func binary(_ data: Data) -> ExportArtifact {
            ExportArtifact(data: data, text: nil, fileExtension: format.fileExtension,
                           utTypeIdentifier: format.utTypeIdentifier, suggestedFilename: filename)
        }

        switch format {
        case .shareURL: return text(PaletteShareLink.url(for: palette))
        case .hexList, .rgbList, .hslList, .oklchList: return text(TextExporter.list(context))
        case .cssVariables: return text(CSSExporter.variables(context))
        case .cssClasses: return text(CSSExporter.classes(context))
        case .cssOKLCH: return text(CSSExporter.oklch(context))
        case .swiftCode: return text(SwiftCodeExporter.code(context))
        case .jsonTokens: return text(JSONTokenExporter.json(context))
        case .tailwind: return text(CSSExporter.tailwind(context))
        case .svg: return text(SVGExporter.svg(context))
        case .gpl: return text(GPLFormat.write(context))
        case .png: return binary(try PaletteSheetRenderer.png(palette, options: options))
        case .pdf: return binary(try PaletteSheetRenderer.pdf(palette, options: options))
        case .ase: return binary(ASEFormat.write(context))
        }
    }
}
