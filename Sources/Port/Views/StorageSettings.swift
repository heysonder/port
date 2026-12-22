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
        if parts.count <= 5 { return best(parts, in: room).tiles }
        let whole = parts.reduce(0) { $0 + $1.weight }
        var cut = 1, sum = first.weight
        while cut < parts.count - 1, sum + parts[cut].weight / 2 < whole / 2 { sum += parts[cut].weight; cut += 1 }
        let share = CGFloat(whole > 0 ? sum / whole : 0.5)
        let (one, two) = room.width >= room.height
            ? room.divided(atDistance: room.width * share, from: .minXEdge)
            : room.divided(atDistance: room.height * share, from: .minYEdge)
        return lay(Array(parts[..<cut]), in: one) + lay(Array(parts[cut...]), in: two)
    }

    /// A few parts, cut every way there is, and the way kept that leaves the most of them wide enough for a name.
    private static func best(_ parts: [Weighed], in room: CGRect) -> (tiles: [Tile], cost: Double) {
        if parts.count == 1 {
            let (width, height) = (max(1, Double(room.width)), max(1, Double(room.height)))
            let cost = 5 * max(0, 1 - width / 96) + 5 * max(0, 1 - height / 56) + 0.3 * abs(log2(width / height / 1.3))
            return ([Tile(part: parts[0].part, color: parts[0].color, frame: room)], cost)
        }
        let whole = parts.reduce(0) { $0 + $1.weight }
        var found: (tiles: [Tile], cost: Double)?
        for cut in 1..<parts.count {
            let one = Array(parts[..<cut]), two = Array(parts[cut...])
            let share = CGFloat(whole > 0 ? one.reduce(0) { $0 + $1.weight } / whole : 0.5)
            for (length, edge) in [(room.width, CGRectEdge.minXEdge), (room.height, .minYEdge)] {
                let halves = room.divided(atDistance: length * share, from: edge)
                let (a, b) = (best(one, in: halves.slice), best(two, in: halves.remainder))
                if a.cost + b.cost < found?.cost ?? .infinity { found = (a.tiles + b.tiles, a.cost + b.cost) }
            }
        }
        return found ?? ([], 0)
    }

    /// The games as a mosaic, each as large as the room it takes and wearing its artwork. Beside them, everything
    /// else as one even grid of quiet tiles: those are all small, and squeezing them into the mosaic made them
    /// slivers nobody could read.
    private func mosaic(_ storage: Storage) -> some View {
        GeometryReader { space in
            let all = storage.parts.enumerated().map { Weighed(part: $1, color: color($1, $0), weight: Double($1.bytes)) }
            let games = all.filter { $0.part.kind == .game }, rest = all.filter { $0.part.kind != .game }.map(\.part)
            let least = games.reduce(0) { $0 + $1.weight } * 0.08   // a small game still gets a tile with its name on it
            let columns = games.isEmpty ? 4 : 2, rows = max(1, Int((Double(rest.count) / Double(columns)).rounded(.up)))
            let grid = rest.isEmpty ? 0 : games.isEmpty ? space.size.width : min(190, space.size.width * 0.34)
            let room = CGRect(x: 0, y: 0, width: space.size.width - grid, height: space.size.height)
            ZStack(alignment: .topLeading) {
                ForEach(Self.lay(games.map { Weighed(part: $0.part, color: $0.color, weight: max($0.weight, least)) }, in: room)) { tile in
                    self.tile(tile).offset(x: tile.frame.minX + 1.5, y: tile.frame.minY + 1.5)
                }
                ForEach(Array(rest.enumerated()), id: \.element.id) { index, part in
                    let row = index / columns, column = index % columns
                    // The last one takes the rest of its row when it is alone there.
                    let span = index == rest.count - 1 ? columns - column : 1
                    let width = grid / CGFloat(columns), height = space.size.height / CGFloat(rows)
                    chip(part, CGSize(width: width * CGFloat(span) - 3, height: height - 3))
                        .offset(x: room.width + CGFloat(column) * width + 1.5, y: CGFloat(row) * height + 1.5)
                }
            }
        }
        .frame(height: 240)
        .animation(.easeOut(duration: 0.12), value: pointedAt)
        .accessibilityHidden(true)   // the rows say the same
    }

    private func tile(_ tile: Tile) -> some View {
        let part = tile.part, size = CGSize(width: max(0, tile.frame.width - 3), height: max(0, tile.frame.height - 3))
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [tile.color.opacity(0.9), tile.color.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let game = part.game, let banner = banners[game] {
                Image(decorative: banner, scale: 1).resizable().aspectRatio(contentMode: .fill).frame(width: size.width, height: size.height).clipped()
            }
            LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
            if size.width > 48, size.height > 40 {
                VStack(alignment: .leading, spacing: 1) {
                    Text(part.name).font(.system(size: 12, weight: .semibold)).lineLimit(size.height > 70 ? 2 : 1)
                    Text(label(part.bytes)).font(.system(size: 11)).minimumScaleFactor(0.8).opacity(0.8).monospacedDigit().lineLimit(1)
                }
                .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                .padding(size.width < 80 || size.height < 56 ? 7 : 9)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .modifier(Pointable(part: part, shape: shape, pointedAt: $pointedAt) { model.reveal(part.folder) })
        .help("\(part.name), \(label(part.bytes))")
    }

    /// One of the things that aren't games: its sign, its name and its size, the same in every one. They share a
    /// single quiet look so that the artwork beside them is what has the color.
    private func chip(_ part: Storage.Part, _ size: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return ZStack(alignment: .topTrailing) {
            LinearGradient(colors: [Color.white.opacity(0.11), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom)
            Group {
                if part.kind == .other {
                    Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 22, height: 22)
                } else {
                    Image(systemName: symbol(part.kind)).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.45)).frame(width: 22, height: 22)
                }
            }
            .padding(5)
            VStack(alignment: .leading, spacing: 1) {
                Text(short(part)).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Text(label(part.bytes)).font(.system(size: 10.5)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(width: max(0, size.width), height: max(0, size.height))
        .clipShape(shape)
        .modifier(Pointable(part: part, shape: shape, pointedAt: $pointedAt) { model.reveal(part.folder) })
        .help("\(part.name), \(label(part.bytes))")
    }

    /// What every tile does under the pointer: lifts a little, and shows its folder when clicked.
    private struct Pointable<S: InsettableShape>: ViewModifier {
        let part: Storage.Part
        let shape: S
        @Binding var pointedAt: String?
        let open: () -> Void

        func body(content: Content) -> some View {
            content
                .brightness(pointedAt == part.id ? 0.08 : 0)
                .overlay { shape.strokeBorder(.white.opacity(pointedAt == part.id ? 0.3 : 0.1), lineWidth: 1) }
                .contentShape(Rectangle())
                .onHover { pointedAt = $0 ? part.id : pointedAt == part.id ? nil : pointedAt }
                .onTapGesture(perform: open)
        }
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
                Color.white.opacity(0.08).overlay { Image(systemName: symbol(part.kind)).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.7)) }
            }
        }
        .frame(width: 30, height: 30).clipShape(shape)
    }

    /// A tile in the grid has room for a word or two. The list has the whole name.
    private func short(_ part: Storage.Part) -> String {
        switch part.kind {
        case .windows: "Windows"
        case .saves: "Saves"
        default: part.name
        }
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
        // Everything that isn't a game is one family, a blue-gray from light to dark, in a fixed order.
        case .steam: Color(red: 0.62, green: 0.70, blue: 0.82)
        case .backups: Color(red: 0.55, green: 0.62, blue: 0.74)
        case .windows: Color(red: 0.48, green: 0.55, blue: 0.67)
        case .shaders: Color(red: 0.42, green: 0.48, blue: 0.60)
        case .saves: Color(red: 0.36, green: 0.42, blue: 0.53)
        case .engine: Color(red: 0.31, green: 0.36, blue: 0.46)
        case .other: Color(red: 0.27, green: 0.31, blue: 0.40)
        }
    }

    private func label(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}
