import SwiftUI

/// The color a game's own icon is made of, for its Play button.
struct GameAccent: Equatable {
    let fill: Color
    /// Black or white, whichever reads better on it.
    let text: Color

    /// What a button wears until the color is known, and for a game with no art at all.
    static let plain = GameAccent(fill: .white, text: .black)

    /// Colors found since Port opened, so going back to a game starts in its color.
    @MainActor private(set) static var known: [Int: GameAccent] = [:]

    /// Finds the color and hands it over gradually, in step with the banner coming into focus.
    @MainActor static func fadeIn(for id: Int, orFrom picture: CGImage?, apply: (GameAccent) -> Void) async {
        let found = await load(for: id, orFrom: picture), isNew = known[id] != found
        known[id] = found
        if isNew, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            withAnimation(.easeOut(duration: 0.8)) { apply(found) }
        } else { apply(found) }
    }

    static func load(for id: Int, orFrom picture: CGImage? = nil) async -> GameAccent {
        await Task.detached(priority: .userInitiated) {
            let icon = GameShortcuts.iconFile(for: id).flatMap(GameShortcuts.picture)
            let art = icon ?? Artwork.cached(for: id).flatMap(GameShortcuts.picture) ?? picture
            return art.flatMap(accent) ?? plain
        }.value
    }

    /// The strongest color in the picture. One with hardly any color gives its light tone instead, such as cream.
    private static func accent(of art: CGImage) -> GameAccent? {
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(art, in: CGRect(x: 0, y: 0, width: side, height: side))

        typealias Sum = (weight: Double, red: Double, green: Double, blue: Double, count: Int)
        let none: Sum = (0, 0, 0, 0, 0)
        var hues = [Sum](repeating: none, count: 24), light = none
        var solid = 0
        func add(_ sum: inout Sum, _ weight: Double, _ r: Double, _ g: Double, _ b: Double) {
            sum = (sum.weight + weight, sum.red + r * weight, sum.green + g * weight, sum.blue + b * weight, sum.count + 1)
        }
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 200 {
            solid += 1
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            let high = max(r, g, b), spread = high - min(r, g, b)
            let saturation = high > 0 ? spread / high : 0
            if saturation > 0.35, high > 0.25 {
                var hue = high == r ? (g - b) / spread : high == g ? 2 + (b - r) / spread : 4 + (r - g) / spread
                if hue < 0 { hue += 6 }
                add(&hues[min(23, Int(hue * 4))], saturation * high, r, g, b)
            } else if high > 0.6 {
                add(&light, 1, r, g, b)
            }
        }
        guard solid > 0 else { return nil }

        // A hue and its neighbors count as one color, so a shaded one isn't split up and outvoted.
        let groups: [Sum] = hues.indices.map { i in
            var group = none
            for part in [hues[(i + 23) % 24], hues[i], hues[(i + 1) % 24]] {
                group.weight += part.weight
                group.red += part.red
                group.green += part.green
                group.blue += part.blue
                group.count += part.count
            }
            return group
        }
        let strongest = groups.max { $0.weight < $1.weight } ?? none
        let chosen = strongest.count * 12 > solid ? strongest : light
        guard chosen.weight > 0 else { return nil }
        var (r, g, b) = (chosen.red / chosen.weight, chosen.green / chosen.weight, chosen.blue / chosen.weight)
        // Bright enough to stand out on Port's near-black background.
        let lift = max(1, 0.68 / max(r, g, b))
        (r, g, b) = (min(1, r * lift), min(1, g * lift), min(1, b * lift))
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        return GameAccent(fill: Color(.sRGB, red: r, green: g, blue: b), text: luminance > 0.2 ? .black : .white)
    }
}
