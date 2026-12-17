import SwiftUI

/// Every achievement of a game: which you have, how far along the others are, and guides for getting them.
struct AchievementsPanel: View {
    private enum Filter: String, CaseIterable { case all = "All", locked = "Locked", unlocked = "Unlocked" }

    let game: Int
    let name: String
    /// The one that was clicked.
    let start: String?
    @State private var items: [Achievement]?
    @State private var filter = Filter.all

    private var shown: [Achievement] {
        (items ?? []).filter { filter == .all || (filter == .unlocked) == ($0.unlocked != nil) }
    }

    var body: some View {
        PanelFrame {
            ScrollViewReader { scroller in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        header.padding(.horizontal, 10).padding(.bottom, 12)
                        ForEach(shown) { AchievementRow(item: $0, isPointedOut: $0.id == start).id($0.id) }
                        if let items, items.isEmpty {
                            Text("Steam hasn't saved this game's achievements on this Mac yet. Play it once and they'll be here.")
                                .font(.system(size: 13)).foregroundStyle(Theme.dim).padding(10)
                        }
                    }
                    .padding(18)
                }
                .task(id: game) {
                    items = await Achievement.all(of: game)
                    guard let start else { return }
                    try? await Task.sleep(for: .milliseconds(60))   // the rows have to exist first
                    scroller.scrollTo(start, anchor: .center)
                }
            }
        } buttons: {
            if let guides = Achievement.guides(for: game) {
                Button("Achievement Guides") { NSWorkspace.shared.open(guides) }.buttonStyle(QuietButton(large: true))
                    .help("Guides that players wrote, on Steam's website")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(name).font(.system(size: 22, weight: .bold)).lineLimit(1)
                Spacer()
                Picker("Show", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if let items, !items.isEmpty {
                let got = items.count { $0.unlocked != nil }
                HStack(spacing: 12) {
                    ProgressView(value: Double(got), total: Double(items.count)).tint(.white)
                    Text("\(got) of \(items.count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.dim).fixedSize()
                }
            }
        }
    }
}

private struct AchievementRow: View {
    let item: Achievement
    let isPointedOut: Bool
    @State private var isHovering = false
    @State private var isRevealed = false

    private var hides: Bool { item.isSecret && !isRevealed }

    var body: some View {
        HStack(spacing: 14) {
            Picture(url: item.image, side: 128, blur: 8)
                .frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white.opacity(item.unlocked == nil ? 0.85 : 1))
                if hides {
                    Button("Secret. Click to see how to get it.") { isRevealed = true }
                        .buttonStyle(.plain).font(.system(size: 12)).italic().foregroundStyle(Theme.dim)
                } else if !item.detail.isEmpty {
                    Text(item.detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
                }
                if let progress = item.progress {
                    HStack(spacing: 8) {
                        ProgressView(value: progress).tint(.white).frame(width: 140)
                        Text("\(Int(item.current)) of \(Int(item.goal))").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Theme.dim)
                    }
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                if let unlocked = item.unlocked {
                    Label(unlocked.formatted(date: .abbreviated, time: .omitted), systemImage: "checkmark").foregroundStyle(Theme.live)
                } else if isHovering, let guides = item.guides {
                    Button("Find a Guide") { NSWorkspace.shared.open(guides) }.buttonStyle(QuietButton())
                }
                if item.players > 0, item.unlocked != nil || !isHovering {
                    Text("\(item.players.formatted(.number.precision(.fractionLength(0...1))))% of players").foregroundStyle(Theme.dim)
                }
            }
            .font(.system(size: 11.5)).monospacedDigit().fixedSize()
        }
        .padding(10).frame(minHeight: 66)
        .background(Color.white.opacity(isPointedOut ? 0.09 : isHovering ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu { if let guides = item.guides { Button("Find a Guide") { NSWorkspace.shared.open(guides) } } }
    }
}
