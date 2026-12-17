import CoreGraphics
import CoreImage

/// Turns a game's flat Windows icon into a Mac one with depth. The picture is taken apart into a background and one
/// or two layers, which are stacked with shadows and lit edges, the way Icon Composer does it. macOS adds the glass
/// edge of the tile itself.
enum GameIcon {
    private static let full = 1024
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let plate = CGRect(x: 100, y: 100, width: 824, height: 824)

    static func tile(_ art: CGImage, side: Int) -> CGImage? {
        guard let context = canvas(full), let picture = Pixels(art, longest: 512) else { return nil }
        context.addPath(CGPath(roundedRect: plate, cornerWidth: 185, cornerHeight: 185, transform: nil))
        context.clip()
        let isWhole = art.width != art.height || picture.reachesCorners
        if isWhole {
            if let (background, front) = picture.peeled() {
                shade(context, from: background.lighter(0.10), to: background.darker(0.16))
                front.layers().forEach { raise($0, in: fitted(art, plate, filling: true), on: context) }
            } else {   // a scene, or several colors to the edges: there is nothing to lift out of it
                context.draw(art, in: fitted(art, plate, filling: true))
                // Light from above. It also keeps the colors: with dark icons, macOS swaps a perfectly flat one for black.
                let light = [CGColor(gray: 1, alpha: 0.12), CGColor(gray: 1, alpha: 0)], dark = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.18)]
                for (colors, top, bottom) in [(light, plate.maxY, plate.midY), (dark, plate.midY, plate.minY)] {
                    guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) else { continue }
                    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [])
                }
            }
        } else {
            shade(context, from: Tone(r: 0.130, g: 0.130, b: 0.130), to: Tone(r: 0.060, g: 0.060, b: 0.060))   // as macOS has it behind dark icons
            let room = fitted(art, plate.insetBy(dx: 92, dy: 92), filling: false)
            picture.layers().forEach { raise($0, in: room, on: context) }
        }
        guard let image = context.makeImage(), side != full else { return context.makeImage() }
        let small = canvas(side)
        small?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return small?.makeImage()
    }

    /// The same parts as files for Icon Composer, which does the shadows and light itself: pictures the size of the whole
    /// tile, front one first, and the color behind them.
    static func parts(_ art: CGImage) -> (layers: [CGImage], background: Tone?)? {
        guard let picture = Pixels(art, longest: 512) else { return nil }
        let room = CGRect(x: 0, y: 0, width: full, height: full)
        if art.width != art.height || picture.reachesCorners {
            if let (background, front) = picture.peeled() {
                return (front.layers().reversed().compactMap { $0.image.flatMap { smoothed($0, in: fitted(art, room, filling: true)) } }, background)
            }
            let whole = canvas(full)
            whole?.draw(art, in: fitted(art, room, filling: true))
            return whole?.makeImage().map { ([$0], nil) }
        }
        let inner = fitted(art, room.insetBy(dx: 114, dy: 114), filling: false)
        return (picture.layers().reversed().compactMap { $0.image.flatMap { smoothed($0, in: inner) } }, nil)
    }

    // MARK: Drawing

    private static func canvas(_ side: Int) -> CGContext? {
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .high
        return context
    }

    private static func fitted(_ art: CGImage, _ room: CGRect, filling: Bool) -> CGRect {
        let width = CGFloat(art.width), height = CGFloat(art.height)
        let scale = filling ? max(room.width / width, room.height / height) : min(room.width / width, room.height / height)
        return CGRect(x: room.midX - width * scale / 2, y: room.midY - height * scale / 2, width: width * scale, height: height * scale)
    }

    private static func shade(_ context: CGContext, from top: Tone, to bottom: Tone) {
        guard let gradient = CGGradient(colorsSpace: space, colors: [top.color, bottom.color] as CFArray, locations: nil) else { return }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: plate.maxY), end: CGPoint(x: 0, y: plate.minY), options: [])
    }

    /// Draws one layer above what is there: its shadow, itself, and light along its upper and lower edges.
    private static func raise(_ pixels: Pixels, in rect: CGRect, on context: CGContext) {
        guard let flat = pixels.image, let image = smoothed(flat, in: rect) else { return }
        let all = CGRect(x: 0, y: 0, width: full, height: full)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: CGColor(gray: 0, alpha: 0.55))
        context.draw(image, in: all)
        context.restoreGState()
        for (shift, strength) in [(CGFloat(-5), 0.5), (4, 0.22)] {
            guard let rim = canvas(full) else { continue }
            rim.draw(image, in: all)
            rim.setBlendMode(.sourceIn)
            rim.setFillColor(CGColor(gray: 1, alpha: 1))
            rim.fill(all)
            rim.setBlendMode(.destinationOut)
            rim.draw(image, in: all.offsetBy(dx: 0, dy: shift))
            guard let light = rim.makeImage() else { continue }
            context.saveGState()
            context.setAlpha(strength)
            context.draw(light, in: all)
            context.restoreGState()
        }
    }

    /// The layer at its place on the full canvas. Windows icons are small and often have hard, stepped edges, which
    /// show at this size: the outline is softened by a pixel of the original and then drawn sharp again.
    private static func smoothed(_ image: CGImage, in rect: CGRect) -> CGImage? {
        guard let context = canvas(full) else { return nil }
        context.draw(image, in: rect)
        guard let placed = context.makeImage() else { return nil }
        let input = CIImage(cgImage: placed), step = rect.width / CGFloat(image.width)
        guard step > 1.2 else { return placed }
        let outline = input.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 1), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 1), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
            .clampedToExtent().applyingGaussianBlur(sigma: step * 1.5)
            .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: step * 2.2, kCIInputBrightnessKey: -0.06])
            .applyingFilter("CIColorClamp").cropped(to: input.extent)
        let result = input.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: outline])
        return CIContext(options: [.workingColorSpace: NSNull()]).createCGImage(result, from: CGRect(x: 0, y: 0, width: full, height: full), format: .RGBA8, colorSpace: space)
    }

    // MARK: Taking it apart

    struct Tone {
        var r: Double, g: Double, b: Double
        var color: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        var light: Double { 0.3 * r + 0.59 * g + 0.11 * b }
        func lighter(_ by: Double) -> Tone { Tone(r: r + (1 - r) * by, g: g + (1 - g) * by, b: b + (1 - b) * by) }
        func darker(_ by: Double) -> Tone { Tone(r: r * (1 - by), g: g * (1 - by), b: b * (1 - by)) }
        func distance(_ o: Tone) -> Double { max(abs(r - o.r), abs(g - o.g), abs(b - o.b)) }
        func mixed(_ o: Tone, _ t: Double) -> Tone { Tone(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
    }

    /// A picture as colors and how solid each is.
    struct Pixels {
        let width: Int, height: Int
        var tones: [Tone], solid: [Double]

        init?(_ art: CGImage, longest: Int) {
            let scale = min(1, Double(longest) / Double(max(art.width, art.height)))
            width = max(1, Int(Double(art.width) * scale)); height = max(1, Int(Double(art.height) * scale))
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            guard let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: GameIcon.space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(art, in: CGRect(x: 0, y: 0, width: width, height: height))
            solid = (0..<width * height).map { Double(bytes[$0 * 4 + 3]) / 255 }
            tones = (0..<width * height).map { i in
                let alpha = max(1, Double(bytes[i * 4 + 3]))
                return Tone(r: min(1, Double(bytes[i * 4]) / alpha), g: min(1, Double(bytes[i * 4 + 1]) / alpha), b: min(1, Double(bytes[i * 4 + 2]) / alpha))
            }
        }

        var image: CGImage? {
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            for i in 0..<width * height where solid[i] > 0 {
                for (n, part) in [tones[i].r, tones[i].g, tones[i].b, 1].enumerated() { bytes[i * 4 + n] = UInt8((max(0, min(1, part)) * solid[i] * 255).rounded()) }
            }
            return CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: GameIcon.space,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }

        var reachesCorners: Bool {
            let x = width / 32, y = height / 32
            return [(x, y), (width - 1 - x, y), (x, height - 1 - y), (width - 1 - x, height - 1 - y)].allSatisfy { solid[$0.1 * width + $0.0] > 0.8 }
        }

        private static func average(_ tones: [Tone]) -> Tone {
            let count = Double(max(1, tones.count))
            return Tone(r: tones.reduce(0) { $0 + $1.r } / count, g: tones.reduce(0) { $0 + $1.g } / count, b: tones.reduce(0) { $0 + $1.b } / count)
        }

        private static func ramp(_ value: Double, _ low: Double, _ high: Double) -> Double { max(0, min(1, (value - low) / (high - low))) }

        /// The one color behind everything, and what is in front of it. Nil unless the edges are all that color.
        func peeled() -> (Tone, Pixels)? {
            let edge = (0..<width * height).filter { $0 % width < 2 || $0 % width >= width - 2 || $0 / width < 2 || $0 / width >= height - 2 }.map { tones[$0] }
            let back = Self.average(edge)
            guard Double(edge.filter { $0.distance(back) < 0.08 }.count) > 0.97 * Double(edge.count) else { return nil }
            var front = self
            for i in tones.indices {
                let cover = Self.ramp(tones[i].distance(back), 0.06, 0.35)
                front.solid[i] = cover
                if cover > 0 { front.tones[i] = back.mixed(tones[i], 1 / cover) }   // without the color that shone through
            }
            let share = front.solid.reduce(0, +) / Double(front.solid.count)
            return share > 0.02 && share < 0.8 ? (back, front) : nil
        }

        /// The layers from back to front. A picture in two tones is a dark shape with a light one on it.
        func layers() -> [Pixels] {
            let inside = tones.indices.filter { solid[$0] > 0.9 }
            guard let first = inside.min(by: { tones[$0].light < tones[$1].light }), let last = inside.max(by: { tones[$0].light < tones[$1].light }) else { return [self] }
            var dark = tones[first], light = tones[last]
            guard light.light - dark.light > 0.35 else { return [self] }
            for _ in 0..<4 {
                let groups = Dictionary(grouping: inside) { tones[$0].distance(dark) < tones[$0].distance(light) }
                dark = Self.average(groups[true, default: []].map { tones[$0] })
                light = Self.average(groups[false, default: []].map { tones[$0] })
            }
            let near = inside.filter { min(tones[$0].distance(dark), tones[$0].distance(light)) < 0.12 }
            let lit = Double(inside.filter { tones[$0].distance(light) < 0.12 }.count) / Double(inside.count)
            guard Double(near.count) > 0.85 * Double(inside.count), lit > 0.1, lit < 0.9 else { return [self] }
            var base = self, top = self
            for i in tones.indices {
                base.tones[i] = dark
                top.tones[i] = light
                let toLight = tones[i].distance(light), toDark = tones[i].distance(dark)
                top.solid[i] = solid[i] * Self.ramp(toDark / max(0.001, toDark + toLight), 0.15, 0.85)
            }
            return [base, top]
        }
    }
}
