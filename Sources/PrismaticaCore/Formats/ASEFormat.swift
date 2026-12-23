import Foundation
import ColorEngine

/// Adobe Swatch Exchange 1.0 (`.ase`), big-endian binary.
///
/// Layout (as documented publicly, e.g. selapa.net/swatches/colors/fileformats.php
/// and the nsfmc/swatch reference parser):
///
///     "ASEF"  UInt16 major = 1  UInt16 minor = 0  UInt32 blockCount
///     block:  UInt16 type  UInt32 length (bytes after this field)  body
///       0xC001 group start: UInt16 nameLength (UTF-16 units incl. NUL), UTF-16BE name, 0x0000
///       0xC002 group end:   empty body
///       0x0001 color:       name (as above), 4-byte model, Float32 values, UInt16 type
///
/// Models: "RGB " (3 × 0…1), "CMYK" (4 × 0…1), "Gray" (1 × 0…1) and "LAB "
/// where L is stored as 0…1 (multiply by 100) and a/b are in real units
/// (−128…127), relative to D50. Color type: 0 global, 1 spot, 2 normal.
enum ASEFormat {
    static let signature = Data("ASEF".utf8)

    enum BlockType: UInt16 {
        case color = 0x0001
        case groupStart = 0xC001
        case groupEnd = 0xC002
    }

    // MARK: - Writing

    static func write(_ context: ExportContext) -> Data {
        var body = ByteWriter()
        body.block(.groupStart) { $0.name(context.paletteName) }
        for entry in context.entries {
            body.block(.color) { block in
                block.name(context.options.includeNames ? entry.name : entry.srgb.hex)
                block.bytes(Data("RGB ".utf8))
                let rgb = entry.srgb.srgbMappedRGB
                for channel in [rgb.r, rgb.g, rgb.b] { block.float32(Float(channel)) }
                block.uint16(2)
            }
        }
        body.block(.groupEnd) { _ in }

        var file = ByteWriter()
        file.bytes(signature)
        file.uint16(1)
        file.uint16(0)
        file.uint32(UInt32(context.entries.count + 2))
        file.bytes(body.data)
        return file.data
    }

    // MARK: - Reading

    struct Group {
        var name: String?
        var swatches: [Swatch]
    }

    /// Returns groups in file order. Colors outside any group are collected
    /// into a group with a nil name.
    static func parse(_ data: Data) throws(ImportError) -> [Group] {
        var reader = ByteReader(data: data)
        guard let magic = reader.bytes(4), magic == signature else {
            throw .invalidASE("It doesn’t start with the “ASEF” signature.")
        }
        guard let major = reader.uint16(), reader.uint16() != nil, let blockCount = reader.uint32() else {
            throw .invalidASE("The file header is incomplete.")
        }
        guard major == 1 else { throw .invalidASE("Version \(major) isn’t supported; only version 1 is.") }

        var groups: [Group] = []
        var ungrouped = Group(name: nil, swatches: [])
        var currentGroup: Group?
        for index in 0..<Int(blockCount) {
            let truncated = ImportError.invalidASE("The file ends unexpectedly in block \(index + 1) of \(blockCount).")
            guard let rawType = reader.uint16(), let length = reader.uint32(), let body = reader.bytes(Int(length)) else {
                throw truncated
            }
            var block = ByteReader(data: body)
            switch BlockType(rawValue: rawType) {
            case .groupStart:
                if let open = currentGroup { groups.append(open) }
                currentGroup = Group(name: try block.name(orThrow: truncated), swatches: [])
            case .groupEnd:
                if let open = currentGroup { groups.append(open) }
                currentGroup = nil
            case .color:
                let swatch = try color(&block, truncated: truncated)
                if currentGroup != nil { currentGroup?.swatches.append(swatch) } else { ungrouped.swatches.append(swatch) }
            case nil:
                continue  // Unknown block types are skipped by length, per the format's design.
            }
        }
        if let open = currentGroup { groups.append(open) }
        if !ungrouped.swatches.isEmpty { groups.insert(ungrouped, at: 0) }
        return groups
    }

    private static func color(_ block: inout ByteReader, truncated: ImportError) throws(ImportError) -> Swatch {
        let name = try block.name(orThrow: truncated)
        guard let modelBytes = block.bytes(4) else { throw truncated }
        let model = String(decoding: modelBytes, as: UTF8.self)
        func floats(_ count: Int) throws(ImportError) -> [Double] {
            var values: [Double] = []
            for _ in 0..<count {
                guard let v = block.float32(), v.isFinite else { throw truncated }
                values.append(Double(v))
            }
            return values
        }
        let color: ColorValue
        switch model {
        case "RGB ":
            let v = try floats(3)
            color = ColorValue(rgb: RGB(r: v[0], g: v[1], b: v[2]).clamped, space: .sRGB)
        case "Gray":
            let v = try floats(1)
            color = ColorValue(rgb: RGB(r: v[0], g: v[0], b: v[0]).clamped, space: .sRGB)
        case "CMYK":
            // Naive, profile-free conversion; real CMYK needs an ICC profile.
            let v = try floats(4).map { min(1, max(0, $0)) }
            let k = 1 - v[3]
            color = ColorValue(rgb: RGB(r: (1 - v[0]) * k, g: (1 - v[1]) * k, b: (1 - v[2]) * k), space: .sRGB)
        case "LAB ":
            let v = try floats(3)
            color = ColorSpaces.color(fromCIELab: CIELab(l: v[0] * 100, a: v[1], b: v[2]))
        default:
            throw .unsupportedASEColorModel(model.trimmingCharacters(in: .whitespaces))
        }
        let trimmed = name?.trimmingCharacters(in: .whitespaces) ?? ""
        return Swatch(color: color, customName: trimmed.isEmpty ? nil : trimmed)
    }
}

/// Big-endian byte builder.
private struct ByteWriter {
    var data = Data()

    mutating func bytes(_ d: Data) { data.append(d) }
    mutating func uint16(_ v: UInt16) { withUnsafeBytes(of: v.bigEndian) { data.append(contentsOf: $0) } }
    mutating func uint32(_ v: UInt32) { withUnsafeBytes(of: v.bigEndian) { data.append(contentsOf: $0) } }
    mutating func float32(_ v: Float) { uint32(v.bitPattern) }

    /// UInt16 length in UTF-16 units including the terminator, then UTF-16BE + NUL.
    mutating func name(_ text: String) {
        let units = Array(text.utf16.prefix(Int(UInt16.max) - 1))
        uint16(UInt16(units.count + 1))
        for unit in units { uint16(unit) }
        uint16(0)
    }

    mutating func block(_ type: ASEFormat.BlockType, _ build: (inout ByteWriter) -> Void) {
        var body = ByteWriter()
        build(&body)
        uint16(type.rawValue)
        uint32(UInt32(body.data.count))
        bytes(body.data)
    }
}

/// Bounds-checked big-endian reader; every read returns nil past the end.
private struct ByteReader {
    let data: Data
    var offset = 0

    init(data: Data) {
        self.data = Data(data)  // Rebase so indices start at zero.
    }

    mutating func bytes(_ count: Int) -> Data? {
        guard count >= 0, offset + count <= data.count else { return nil }
        defer { offset += count }
        return data.subdata(in: offset..<offset + count)
    }

    mutating func uint16() -> UInt16? {
        bytes(2).map { $0.reduce(0) { $0 << 8 | UInt16($1) } }
    }

    mutating func uint32() -> UInt32? {
        bytes(4).map { $0.reduce(0) { $0 << 8 | UInt32($1) } }
    }

    mutating func float32() -> Float? { uint32().map(Float.init(bitPattern:)) }

    /// A length-prefixed UTF-16BE name; the trailing NUL is dropped.
    mutating func name(orThrow error: ImportError) throws(ImportError) -> String? {
        guard let length = uint16() else { throw error }
        var units: [UInt16] = []
        for _ in 0..<Int(length) {
            guard let unit = uint16() else { throw error }
            units.append(unit)
        }
        while units.last == 0 { units.removeLast() }
        return units.isEmpty ? nil : String(decoding: units, as: UTF16.self)
    }
}
