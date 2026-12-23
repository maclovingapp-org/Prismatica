// Prints the number of normal on-screen windows owned by a process id.
// Uses window-list metadata only (no screen-recording permission needed).
import CoreGraphics
import Foundation

guard CommandLine.arguments.count > 1, let pid = Int32(CommandLine.arguments[1]) else {
    print(0)
    exit(0)
}
let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let count = info.filter { window in
    (window[kCGWindowOwnerPID as String] as? Int32) == pid
        && (window[kCGWindowLayer as String] as? Int) == 0
        && ((window[kCGWindowBounds as String] as? [String: CGFloat])?["Height"] ?? 0) > 100
}.count
print(count)
