// Prints "<windowID> <width>x<height>" for each normal on-screen window of a
// process (development helper for window-only screenshots).
import CoreGraphics
import Foundation
guard CommandLine.arguments.count > 1, let pid = Int32(CommandLine.arguments[1]) else { exit(1) }
let info = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
for w in info where (w[kCGWindowOwnerPID as String] as? Int32) == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
    let b = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
    guard (b["Height"] ?? 0) > 100, let id = w[kCGWindowNumber as String] as? Int else { continue }
    print("\(id) \(Int(b["Width"] ?? 0))x\(Int(b["Height"] ?? 0)) onscreen=\(w[kCGWindowIsOnscreen as String] as? Bool ?? false)")
}
