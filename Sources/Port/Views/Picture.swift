import ImageIO
import SwiftUI

/// A picture that comes into focus: a skeleton while it loads, then the picture itself, sharpening from a heavy blur.
/// One that has been shown before is simply there.
struct Picture<Missing: View>: View {
    private let key: String
    private let load: () async -> CGImage?
    private let contentMode: ContentMode
    /// How blurred it starts. Small pictures need less.
    private let blur: CGFloat
    /// Shown when there is no picture to be had.
    private let missing: Missing

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: CGImage?
    @State private var radius: CGFloat = 0
    @State private var hasFailed = false

    init(key: String, contentMode: ContentMode = .fill, blur: CGFloat = 28, load: @escaping () async -> CGImage?,
         @ViewBuilder missing: () -> Missing) {
        (self.key, self.contentMode, self.blur, self.load, self.missing) = (key, contentMode, blur, load, missing())
        _image = State(initialValue: PictureStore.shown(key))
    }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: contentMode)
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .blur(radius: radius, opaque: contentMode == .fill)
            } else if hasFailed {
                missing
            } else {
                Skeleton()
            }
        }
        .clipped()
        .task(id: key) {
            if let shown = PictureStore.shown(key) { (image, radius, hasFailed) = (shown, 0, false); return }
            (image, hasFailed) = (nil, false)
            let loaded = await load()
            guard !Task.isCancelled else { return }
            guard let loaded else { hasFailed = true; return }
            PictureStore.keep(loaded, for: key)
            radius = reduceMotion ? 0 : blur
            image = loaded
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(30))   // one frame fully blurred, so there is something to sharpen from
            withAnimation(.easeOut(duration: 0.7)) { radius = 0 }
        }
    }
}

extension Picture where Missing == Color {
    /// A picture at an address, on disk or on the web, made no larger than it will be shown.
    init(url: URL?, side: Int, contentMode: ContentMode = .fill, blur: CGFloat = 28) {
        self.init(url: url, side: side, contentMode: contentMode, blur: blur) { Theme.raised }
    }
}

extension Picture {
    init(url: URL?, side: Int, contentMode: ContentMode = .fill, blur: CGFloat = 28, @ViewBuilder missing: () -> Missing) {
        self.init(key: "\(url?.absoluteString ?? "none") \(side)", contentMode: contentMode, blur: blur,
                  load: { await PictureStore.load(url, side: side) }, missing: missing)
    }
}

/// Where a picture is about to be: a dark tile with a slow sheen passing over it.
struct Skeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { timeline in
            // Every skeleton reads the same clock, so a wall of them shines together.
            let phase = reduceMotion ? 0.5 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            let x = phase * 3 - 1
            Color(white: 0.10)
                .overlay {
                    LinearGradient(colors: [Color(white: 0.10), Color(white: 0.16), Color(white: 0.10)],
                                   startPoint: UnitPoint(x: x - 0.6, y: 0.3), endPoint: UnitPoint(x: x + 0.6, y: 0.7))
                }
        }
        .accessibilityHidden(true)
    }
}

/// Reads and decodes pictures away from the main thread, and keeps the ones that have been shown.
enum PictureStore {
    private final class Entry {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }
    nonisolated(unsafe) private static let cache: NSCache<NSString, Entry> = {   // NSCache is safe to use from any thread
        let cache = NSCache<NSString, Entry>()
        cache.totalCostLimit = 256 << 20
        return cache
    }()

    static func shown(_ key: String) -> CGImage? { cache.object(forKey: key as NSString)?.image }
    static func keep(_ image: CGImage, for key: String) {
        cache.setObject(Entry(image), forKey: key as NSString, cost: image.bytesPerRow * image.height)
    }

    static func load(_ url: URL?, side: Int) async -> CGImage? {
        guard let url else { return nil }
        if url.isFileURL { return await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: url)).flatMap { decode($0, side: side) } }.value }
        guard let (data, response) = try? await URLSession.shared.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return await Task.detached(priority: .userInitiated) { decode(data, side: side) }.value
    }

    /// Decodes straight to the size needed, so drawing it for the first time doesn't hold up the window.
    static func decode(_ data: Data, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
