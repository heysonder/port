import SwiftUI

/// What Port takes up: the figure, the Mac's disk with Port's share shown in its own colors, a mosaic in which
/// each thing is as large as the room it takes, and the list. Pointing at something lifts it a little in the other
/// pictures and changes nothing else, so scrolling past is calm.
struct StorageSettings: View {
    @Environment(AppModel.self) private var model
    @State private var storage: Storage?
    @State private var pointedAt: String?
    /// Each game's wide artwork, its icon and its own color, as they are found.
    @State private var banners: [Int: CGImage] = [:]
    @State private var icons: [Int: CGImage] = [:]
    @State private var accents: [Int: Color] = [:]

    private static let portColor = Color(red: 0.93, green: 0.33, blue: 0.42)

    var body: some View {
        Form {
            if let storage {
                Section { summary(storage) }
                Section("What Port uses") {
                    mosaic(storage).padding(.vertical, 6)
                    ForEach(Array(storage.parts.enumerated()), id: \.element.id) { index, part in row(part, color(part, index), of: storage.port) }
                }
            } else {
                Section {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Measuring…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                }
            }
        }
        .task {
            storage = await Task.detached(priority: .userInitiated) { Storage.measure() }.value
            for id in storage?.parts.compactMap(\.game) ?? [] {
                let found = await Task.detached(priority: .userInitiated) {
                    (Artwork.banner(for: id).flatMap { try? Data(contentsOf: $0) }.flatMap { PictureStore.decode($0, side: 900) },
                     GameShortcuts.icon(for: id, side: 64))
                }.value
                let accent = await GameAccent.load(for: id)
                withAnimation(.easeOut(duration: 0.35)) {
                    banners[id] = found.0
                    icons[id] = found.1
                    if accent != .plain { accents[id] = accent.fill }
                }
            }
        }
    }

    // MARK: The figure and the disk

    private func summary(_ storage: Storage) -> some View {
        let games = storage.parts.filter { $0.kind == .game }.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(label(storage.port)).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                Text(games == 1 ? "for Port and 1 game" : "for Port and \(games) games").foregroundStyle(.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(storage.disk).font(.system(size: 12, weight: .semibold))
                    Text("\(label(storage.free)) free of \(label(storage.total))").font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            disk(storage)
            HStack(spacing: 22) {
                key("Everything else", storage.rest, .white.opacity(0.36))
                key("Port", storage.port, Self.portColor)
                key("Free", storage.free, .white.opacity(0.1))
            }
        }
        .padding(.vertical, 8)
    }

    /// The whole disk. Port's share is made of its own parts, each in its color, so the two pictures are one.
    private func disk(_ storage: Storage) -> some View {
        GeometryReader { space in
            let whole = CGFloat(max(storage.total, 1)), width = space.size.width
            let port = max(10, width * CGFloat(storage.port) / whole)
            HStack(spacing: 2) {
                Rectangle().fill(.white.opacity(0.36)).frame(width: max(3, width * CGFloat(storage.rest) / whole))
                HStack(spacing: 1) {
                    ForEach(Array(storage.parts.enumerated()), id: \.element.id) { index, part in
                        Rectangle().fill(color(part, index))
                            .brightness(pointedAt == part.id ? 0.14 : 0)
                            .frame(width: max(1, port * CGFloat(part.bytes) / CGFloat(max(storage.port, 1)) - 1))
                    }
                }
                .frame(width: port, alignment: .leading).clipped()
                Spacer(minLength: 0)
            }
        }
        .frame(height: 26)
        .background(Color.white.opacity(0.08))
        .clipShape(Capsule(style: .continuous))
        .animation(.easeOut(duration: 0.12), value: pointedAt)
        .accessibilityHidden(true)
    }

    private func key(_ name: String, _ bytes: Int64, _ color: Color) -> some View {
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name).font(.system(size: 12))
            Text(label(bytes)).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    // MARK: The mosaic

    private struct Tile: Identifiable {
        let part: Storage.Part
        let color: Color
        let frame: CGRect
        var id: String { part.id }
    }

    /// A part with the weight its tile is drawn at. The small ones are given enough room to say what they are,
    /// so the mosaic flatters them a little; the list has the true shares.
    private struct Weighed {
        let part: Storage.Part
        let color: Color
        let weight: Double
    }

    /// Splits the parts, largest first, into two lots of about the same weight, cuts the room across its longer
    /// side in that proportion, and does the same again inside each half. That keeps the tiles close to square.
    private static func lay(_ parts: [Weighed], in room: CGRect) -> [Tile] {
        guard let first = parts.first else { return [] }
        if parts.count == 1 { return [Tile(part: first.part, color: first.color, frame: room)] }
        let whole = parts.reduce(0) { $0 + $1.weight }
        var cut = 1, sum = first.weight
        while cut < parts.count - 1, sum + parts[cut].weight / 2 < whole / 2 { sum += parts[cut].weight; cut += 1 }
        let share = CGFloat(whole > 0 ? sum / whole : 0.5)
        let (one, two) = room.width >= room.height
            ? room.divided(atDistance: room.width * share, from: .minXEdge)
            : room.divided(atDistance: room.height * share, from: .minYEdge)
        return lay(Array(parts[..<cut]), in: one) + lay(Array(parts[cut...]), in: two)
    }

    private func mosaic(_ storage: Storage) -> some View {
        GeometryReader { space in
            let least = Double(storage.port) * 0.05
            let parts = storage.parts.enumerated().map { Weighed(part: $1, color: color($1, $0), weight: max(Double($1.bytes), least)) }
            ZStack(alignment: .topLeading) {
                ForEach(Self.lay(parts, in: CGRect(origin: .zero, size: space.size))) { tile in
                    self.tile(tile)
                        .offset(x: tile.frame.minX + 1.5, y: tile.frame.minY + 1.5)
                }
            }
        }
        .frame(height: 210)
        .animation(.easeOut(duration: 0.12), value: pointedAt)
        .accessibilityHidden(true)   // the rows say the same
    }

    private func tile(_ tile: Tile) -> some View {
        let part = tile.part, size = CGSize(width: max(0, tile.frame.width - 3), height: max(0, tile.frame.height - 3))
        let shape = RoundedRectangle(cornerRadius: min(9, min(size.width, size.height) / 3), style: .continuous)
        let isNarrow = size.width < 60, isSmall = size.width < 110 || size.height < 64
        return ZStack(alignment: isNarrow ? .bottom : .bottomLeading) {
            if let game = part.game, let banner = banners[game] {
                Image(decorative: banner, scale: 1).resizable().aspectRatio(contentMode: .fill).frame(width: size.width, height: size.height).clipped()
                LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
            } else {
                poster(part, tile.color, size)
            }
            if size.width > 38, size.height > 40 {
                VStack(alignment: isNarrow ? .center : .leading, spacing: 1) {
                    Text(part.name).font(.system(size: isNarrow ? 9.5 : isSmall ? 10.5 : 12, weight: .semibold))
                        .lineLimit(isSmall && size.height > 48 ? 2 : 1).minimumScaleFactor(0.7).multilineTextAlignment(isNarrow ? .center : .leading)
                    Text(label(part.bytes)).font(.system(size: isNarrow ? 9 : isSmall ? 10 : 11)).opacity(0.8).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                .padding(isNarrow ? 5 : isSmall ? 7 : 9)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .brightness(pointedAt == part.id ? 0.08 : 0)
        .overlay { shape.strokeBorder(.white.opacity(pointedAt == part.id ? 0.3 : 0.1), lineWidth: 1) }
        .contentShape(Rectangle())
        .onHover { pointedAt = $0 ? part.id : pointedAt == part.id ? nil : pointedAt }
        .onTapGesture { model.reveal(part.folder) }
        .help("\(part.name), \(label(part.bytes))")
    }

    /// What a tile without artwork wears, in the manner of the ones with: dark, lit from a corner in its own color,
    /// with its sign large and half out of the frame. Port's own tile has Port's icon there.
    private func poster(_ part: Storage.Part, _ color: Color, _ size: CGSize) -> some View {
        let side = min(max(size.width, size.height) * 0.95, min(size.width, size.height) * 1.5)
        return ZStack {
            Color(white: 0.085)
            color.opacity(0.2)
            RadialGradient(colors: [color.opacity(0.75), color.opacity(0)], center: .topTrailing, startRadius: 0, endRadius: max(size.width, size.height) * 1.05)
            Group {
                if part.kind == .other {
                    Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: side * 0.9, height: side * 0.9)
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                } else {
                    Image(systemName: symbol(part.kind)).font(.system(size: side * 0.62, weight: .bold))
                        .foregroundStyle(LinearGradient(colors: [.white.opacity(0.9), color], startPoint: .top, endPoint: .bottom))
                        .opacity(0.5)
                }
            }
            .rotationEffect(.degrees(-10))
            .position(x: size.width * (size.width < 60 ? 0.6 : 0.74), y: size.height * (size.width < 60 ? 0.24 : 0.3))
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: The list

    private func row(_ part: Storage.Part, _ color: Color, of whole: Int64) -> some View {
        let share = Double(part.bytes) / Double(max(whole, 1))
        return HStack(spacing: 11) {
            badge(part, color)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(part.name)
                    Text(part.detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(share < 0.01 ? "under 1%" : "\(Int((share * 100).rounded()))%").font(.system(size: 11)).foregroundStyle(.tertiary).monospacedDigit()
                    Text(label(part.bytes)).foregroundStyle(.secondary).monospacedDigit()
                }
                GeometryReader { space in
                    Capsule().fill(color).frame(width: max(4, space.size.width * share))
                }
                .frame(height: 4).background(Color.white.opacity(0.07), in: Capsule())
            }
            Button { model.reveal(part.folder) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help("Show in Finder").accessibilityLabel("Show \(part.name) in Finder")
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onHover { pointedAt = $0 ? part.id : pointedAt == part.id ? nil : pointedAt }
        .accessibilityElement(children: .combine)
    }

    /// The game's own icon, or a sign for what the thing is, on its color.
    private func badge(_ part: Storage.Part, _ color: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return Group {
            if let game = part.game, let icon = icons[game] {
                Image(decorative: icon, scale: 2).resizable().interpolation(.high)
            } else {
                color.opacity(0.22).overlay { Image(systemName: symbol(part.kind)).font(.system(size: 13, weight: .semibold)).foregroundStyle(color) }
            }
        }
        .frame(width: 30, height: 30).clipShape(shape)
    }

    private func symbol(_ kind: Storage.Part.Kind) -> String {
        switch kind {
        case .game: "gamecontroller.fill"
        case .steam: "arrow.down.circle.fill"
        case .windows: "macwindow"
        case .saves: "bookmark.fill"
        case .shaders: "sparkles"
        case .engine: "gearshape.2.fill"
        case .backups: "clock.arrow.circlepath"
        case .other: "app.fill"
        }
    }

    private func color(_ part: Storage.Part, _ index: Int) -> Color {
        switch part.kind {
        case .game:
            part.game.flatMap { accents[$0] }
                ?? [Self.portColor, Color(red: 0.98, green: 0.55, blue: 0.36), Color(red: 0.97, green: 0.76, blue: 0.36), Color(red: 0.85, green: 0.45, blue: 0.75)][index % 4]
        case .steam: Color(red: 0.36, green: 0.62, blue: 0.95)
        case .windows: Color(red: 0.35, green: 0.78, blue: 0.85)
        case .saves: Color(red: 0.42, green: 0.82, blue: 0.56)
        case .shaders: Color(red: 0.62, green: 0.52, blue: 0.95)
        case .engine: Color(red: 0.75, green: 0.68, blue: 0.6)
        case .backups: Color(white: 0.6)
        case .other: Color(white: 0.42)
        }
    }

    private func label(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}
