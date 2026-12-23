import AppKit
import ColorEngine
import PrismaticaCore

/// Thin wrapper over the general pasteboard.
enum Pasteboard {
    static func copy(_ string: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(string, forType: .string)
    }

    /// Copies a color as text in `format`, plus an NSColor so it pastes as a
    /// color into apps that accept one.
    static func copy(_ color: ColorValue, format: ColorFormat) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([ColorFormatter.string(color, format: format) as NSString, color.nsColor])
    }

    static func string() -> String? {
        NSPasteboard.general.string(forType: .string)
    }

    static func color() -> ColorValue? {
        if let colors = NSPasteboard.general.readObjects(forClasses: [NSColor.self]) as? [NSColor],
           let first = colors.first, let value = ColorValue(nsColor: first) {
            return value
        }
        if let text = string() { return try? ColorParser.parse(text) }
        return nil
    }

    static func image() -> NSImage? {
        NSPasteboard.general.readObjects(forClasses: [NSImage.self])?.first as? NSImage
    }

    static var hasImage: Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSImage.self], options: nil)
    }
}
