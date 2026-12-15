import CoreGraphics
import Foundation
// pidwins <pid> — every window owned by that process: "id on|off layer x y w h title"
let pid = Int(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list where (w[kCGWindowOwnerPID as String] as? Int) == pid {
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    let n: (String) -> Int = { Int((b[$0] as? Double) ?? 0) }
    print(w[kCGWindowNumber as String] as? Int ?? 0, (w[kCGWindowIsOnscreen as String] as? Bool ?? false) ? "on" : "off",
          w[kCGWindowLayer as String] as? Int ?? 0, n("X"), n("Y"), n("Width"), n("Height"), w[kCGWindowName as String] as? String ?? "")
}
