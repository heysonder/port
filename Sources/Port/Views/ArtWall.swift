import SwiftUI

/// Columns of game covers drifting slowly past, fading into the window on the left, where the words go.
struct ArtWall: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var covers: [URL] = PictureStore.wall
    /// Since when Port has been behind another app, where the wall stands still, and how long it has been in all: the
    /// covers go on from where they were, not from where they would have been.
    @State private var stopped: Date?
    @State private var away: TimeInterval = 0

    /// Well-known games, only for their covers.
    private static let games = [1091500, 1332010, 1145360, 292030, 1422450, 367520, 1174180, 413150, 620, 1245620, 268910, 753640,
                                1086940, 504230, 264710, 632470, 105600, 1868140, 391540, 427520]
    private static let columns = 4, width: CGFloat = 168, gap: CGFloat = 16

    var body: some View {
        GeometryReader { space in
            HStack(spacing: Self.gap) {
                if covers.count >= Self.columns * 3 { ForEach(0..<Self.columns, id: \.self) { column($0) } }
            }
            .rotationEffect(.degrees(7))
            .frame(width: space.size.width + 70, height: space.size.height, alignment: .trailing)
            .mask {   // clear where the words are, however wide the window is
                let words = min(0.75, 430 / max(1, space.size.width))
                LinearGradient(stops: [.init(color: .clear, location: words), .init(color: .black.opacity(0.7), location: words + (1 - words) * 0.55), .init(color: .black, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .padding(.vertical, -400)
            }
            .transition(.opacity)
        }
        .overlay { LinearGradient(colors: [.clear, Theme.background.opacity(0.85)], startPoint: .center, endPoint: .bottom) }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stopped = stopped ?? Date() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if let since = stopped { away += Date().timeIntervalSince(since) }
            stopped = nil
        }
        .task {
            while covers.isEmpty, !Task.isCancelled {   // a Mac that is offline gets them when it isn't
                let found = await Store.games(Self.games, filtered: false).compactMap(\.poster)
                PictureStore.wall = found
                withAnimation(.easeOut(duration: 0.8)) { covers = found }
                if found.isEmpty { try? await Task.sleep(for: .seconds(10)) }
            }
        }
    }

    private func column(_ index: Int) -> some View {
        let mine = covers.enumerated().filter { $0.offset % Self.columns == index }.map(\.element)
        let length = CGFloat(mine.count) * (Self.width * 1.5 + Self.gap)
        return TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || stopped != nil)) { timeline in
            let time = reduceMotion ? 0 : (stopped ?? timeline.date).timeIntervalSinceReferenceDate - away
            let moved = CGFloat((time * (index.isMultiple(of: 2) ? 9 : 12)).truncatingRemainder(dividingBy: Double(length)))
            VStack(spacing: Self.gap) {
                ForEach(0..<mine.count * 2, id: \.self) { place in   // twice over, so that the end runs into the start
                    Picture(url: mine[place % mine.count], side: 504, blur: 20)
                        .frame(width: Self.width, height: Self.width * 1.5)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .offset(y: index.isMultiple(of: 2) ? -moved : moved - length)
        }
        .frame(width: Self.width, height: 0, alignment: .top)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

extension PictureStore {
    /// The covers last shown, so the wall is already there when the next screen has it too.
    @MainActor static var wall: [URL] = []
}
