import SwiftUI

/// Taking Port off the Mac: a choice, one progress bar, and a goodbye. The same shape as first-run setup.
struct UninstallView: View {
    @Environment(AppModel.self) private var model
    let flow: UninstallFlow

    var body: some View {
        Group {
            switch flow.phase {
            case .choosing: choosing
            case .running: running
            case .done: done
            }
        }
        .transition(.opacity)
    }

    private var choosing: some View {
        Opening(title: "Uninstall Port.", detail: "Everything Port put on this Mac goes with it.", backdrop: AnyView(farewell)) {
            VStack(spacing: 10) {
                choice(keeps: true, symbol: "externaldrive", title: "Keep my games and saves",
                       detail: "Steam, your games and what they saved stay on this Mac, ready if Port comes back.")
                choice(keeps: false, symbol: "trash", title: "Remove everything",
                       detail: "Also deletes Steam, every installed game and what the games saved on this Mac.")
            }
            HStack(spacing: 8) {
                Image(systemName: "internaldrive").foregroundStyle(Theme.dim)
                Text(frees).foregroundStyle(Theme.dim)
            }
            .font(.system(size: 12.5))
            HStack(spacing: 10) {
                Button("Uninstall") { withAnimation(.easeOut(duration: 0.3)) { flow.start() } }.buttonStyle(SolidButton())
                Button("Cancel") { withAnimation(.easeOut(duration: 0.3)) { model.uninstall = nil } }.buttonStyle(QuietButton(large: true))
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    private var farewell: some View { FarewellWall(flow: flow, games: model.games.map(\.id)) }

    private var frees: String {
        guard let rest = flow.restSize, flow.keepsGames || flow.gamesSize != nil else { return "Measuring what this frees…" }
        return "Frees \(label(rest + (flow.keepsGames ? 0 : flow.gamesSize ?? 0))) on this Mac. This can't be undone."
    }

    private func choice(keeps: Bool, symbol: String, title: String, detail: String) -> some View {
        let isChosen = flow.keepsGames == keeps
        return Button { flow.keepsGames = keeps } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol).font(.system(size: 17)).frame(width: 24).foregroundStyle(.white.opacity(isChosen ? 1 : 0.55))
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(title).font(.system(size: 13.5, weight: .semibold))
                        Spacer(minLength: 8)
                        if let size = keeps ? nil : flow.gamesSize { Text(label(size)).font(.system(size: 12.5)).foregroundStyle(Theme.dim) }
                    }
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(isChosen ? 0.08 : 0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(isChosen ? 0.95 : 0.12), lineWidth: isChosen ? 2 : 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var running: some View {
        Opening(title: "Uninstalling\nPort.", detail: "This takes a moment. Port quits when it's done.", backdrop: AnyView(farewell)) {
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.raised)
                        Capsule().fill(.white).frame(width: max(4, geometry.size.width * flow.fraction))
                    }
                }
                .frame(height: 4)
                .animation(.linear(duration: 0.25), value: flow.fraction)
                HStack {
                    Text(flow.step)
                    Spacer()
                    Text("\(Int(flow.fraction * 100))%").font(Theme.mono(12))
                }
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.dim)
            }
        }
    }

    private var done: some View {
        Opening(title: "Port is off\nyour Mac.", detail: goodbye, backdrop: AnyView(farewell)) {
            if !flow.left.isEmpty {
                Text("Couldn't delete: \(flow.left.map(\.lastPathComponent).joined(separator: ", "))")
                    .font(.system(size: 12.5)).foregroundStyle(Color.red.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button("Quit Port") { flow.finish() }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction)
                if flow.keepsGames {
                    Button("Show My Games in Finder") { model.reveal(Paths.cellar) }.buttonStyle(QuietButton(large: true))
                }
            }
        }
    }

    private var goodbye: String {
        let freed = flow.freed > 0 ? "\(label(flow.freed)) freed. " : ""
        return freed + (flow.keepsGames ? "Your games and saves are still here. Thanks for playing." : "Nothing of it is left. Thanks for playing.")
    }

    private func label(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}

/// What the uninstall screens show in place of setup's covers: a tilted wall of tiles holding Port's icon and the icons
/// of the games on this Mac. They go out one by one as the uninstall runs. The games stay lit if they are being kept.
private struct FarewellWall: View {
    let flow: UninstallFlow
    let games: [Int]
    @State private var icons: [Int: CGImage] = [:]

    private static let columns = 4, rows = 6, side: CGFloat = 104, gap: CGFloat = 18
    /// Where Port's icon sits, and the places the games take around it, nearest first.
    private static let port = 9
    private static let places = [10, 5, 13, 14, 6, 17, 18, 2, 1, 21, 22, 11, 7, 15, 19, 3]

    var body: some View {
        let shown = Array(games.prefix(Self.places.count))
        GeometryReader { space in
            VStack(spacing: Self.gap) {
                ForEach(0..<Self.rows, id: \.self) { row in
                    HStack(spacing: Self.gap) {
                        ForEach(0..<Self.columns, id: \.self) { column in tile(row * Self.columns + column, shown) }
                    }
                }
            }
            .rotationEffect(.degrees(7))
            .frame(width: space.size.width + 40, height: space.size.height, alignment: .trailing)
            .mask {   // clear where the words are, however wide the window is
                let words = min(0.75, 470 / max(1, space.size.width))
                LinearGradient(stops: [.init(color: .clear, location: words), .init(color: .black, location: words + (1 - words) * 0.5)],
                               startPoint: .leading, endPoint: .trailing)
                    .padding(.vertical, -400)
            }
        }
        .overlay { LinearGradient(colors: [.clear, Theme.background.opacity(0.85)], startPoint: .center, endPoint: .bottom) }
        .clipped()
        .allowsHitTesting(false).accessibilityHidden(true)
        .task {
            for id in shown {
                if let icon = await Task.detached(operation: { GameShortcuts.icon(for: id, side: 208) }).value { icons[id] = icon }
            }
        }
    }

    /// How much of a tile's picture is left. Tiles go in turn, Port's last.
    private func left(turn: Int, of turns: Int) -> Double {
        switch flow.phase {
        case .choosing: 1
        case .running: min(1, max(0, Double(turns) * (1 - flow.fraction) - Double(turns - 1 - turn)))
        case .done: 0
        }
    }

    @ViewBuilder private func tile(_ place: Int, _ shown: [Int]) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let index = Self.places.firstIndex(of: place).flatMap { $0 < shown.count ? $0 : nil }
        let turns = (flow.keepsGames ? 0 : shown.count) + 1
        ZStack {
            shape.fill(.white.opacity(0.035))
            shape.strokeBorder(.white.opacity(0.07), lineWidth: 1)
            if place == Self.port {
                let left = left(turn: turns - 1, of: turns)
                Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).padding(-6)
                    .opacity(left).scaleEffect(0.8 + 0.2 * left)
            } else if let index, let icon = icons[shown[index]] {
                let left = flow.keepsGames ? 1 : left(turn: shown.count - 1 - index, of: turns)
                Image(decorative: icon, scale: 2).resizable().interpolation(.high).clipShape(shape)
                    .opacity((flow.keepsGames ? 0.85 : 0.6) * left).scaleEffect(0.8 + 0.2 * left)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .animation(.easeInOut(duration: 0.5), value: flow.fraction)
        .animation(.easeInOut(duration: 0.5), value: flow.phase)
        .animation(.easeInOut(duration: 0.3), value: flow.keepsGames)
    }
}
