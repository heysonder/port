import SwiftUI

/// Something a game supports, shown as a small badge on its page.
struct Badge: Identifiable, Hashable {
    let name: String
    let symbol: String
    /// What it means, for someone who hasn't met the term.
    let meaning: String
    /// For a badge whose symbol says something by its color.
    var tint: Color?
    var id: String { name }

    /// The store's feature names worth a badge. It splits some hairs (four kinds of co-op, three of controller
    /// support), so several names can share one.
    private static let known: [(names: Set<String>, badge: Badge)] = [
        (["Single-player"], Badge(name: "Single-player", symbol: "person.fill",
               meaning: "You can play it on your own.")),
        (["Multi-player", "MMO"], Badge(name: "Multiplayer", symbol: "person.2.fill",
               meaning: "You can play with or against other people.")),
        (["Co-op", "Online Co-op", "LAN Co-op", "Shared/Split Screen Co-op"], Badge(name: "Co-op", symbol: "person.3.fill",
               meaning: "You and other players are on the same side, working together.")),
        (["PvP", "Online PvP", "LAN PvP", "Shared/Split Screen PvP"], Badge(name: "PvP", symbol: "scope",
               meaning: "Player versus player: you compete against real people instead of the computer.")),
        (["Cross-Platform Multiplayer"], Badge(name: "Cross-play", symbol: "arrow.left.arrow.right",
               meaning: "You can play with people who have the game on another kind of computer, such as Windows and Linux. For some games that includes consoles.")),
        (["Full controller support", "Partial Controller Support", "DualSense Controller Support", "Xbox Controller Support"],
         Badge(name: "Controller", symbol: "gamecontroller.fill",
               meaning: "It works with a game controller. Some games still need a mouse and keyboard for a few things, such as menus.")),
        (["Steam Achievements"], Badge(name: "Achievements", symbol: "trophy.fill",
               meaning: "Goals the game sets for you. Steam keeps track of the ones you reach.")),
        (["Steam Cloud"], Badge(name: "Cloud Saves", symbol: "icloud.fill",
               meaning: "Steam keeps a copy of your saves online, so you can carry on from another computer.")),
        (["Steam Workshop"], Badge(name: "Workshop", symbol: "hammer.fill",
               meaning: "Players make extra content for this game, such as maps, mods and skins, and share it on Steam.")),
    ]

    static let metalFX = Badge(name: "MetalFX", symbol: "sparkles",
                               meaning: "Apple's version of DLSS. The game draws fewer pixels and your Mac fills in the rest, so it runs faster and still looks sharp. Turn on DLSS in the game's video settings to use it.")

    static let unreleased = Badge(name: "In Development", symbol: "wrench.and.screwdriver.fill",
                                  meaning: "This game isn't officially out yet. Its makers are still working on it, so things can change or break.")

    static func all(for features: [String]) -> [Badge] {
        known.filter { !$0.names.isDisjoint(with: features) }.map(\.badge)
    }
}

/// Clicking a badge explains it.
struct BadgeView<Extra: View>: View {
    let badge: Badge
    /// Shown under the explanation.
    @ViewBuilder var extra: Extra
    @State private var isExplaining = false
    @State private var isHovering = false

    var body: some View {
        Button { isExplaining.toggle() } label: { label }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovering)
            .accessibilityHint("Explains what this means")
            .popover(isPresented: $isExplaining, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Label(badge.name, systemImage: badge.symbol).font(.system(size: 13, weight: .semibold))
                    Text(badge.meaning)
                        .font(.system(size: 12.5)).foregroundStyle(.secondary).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    extra
                }
                .padding(14)
                .frame(width: 260, alignment: .leading)
            }
    }

    private var label: some View {
        HStack(spacing: 6) {
            Image(systemName: badge.symbol).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(badge.tint ?? .white.opacity(0.65))
            Text(badge.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color.white.opacity(isHovering || isExplaining ? 0.12 : 0.06), in: Capsule())
        .overlay { Capsule().strokeBorder(Theme.line, lineWidth: 1) }
        .contentShape(Capsule())
    }
}

extension BadgeView where Extra == EmptyView {
    init(badge: Badge) { self.init(badge: badge) {} }
}

/// Lays badges out left to right and starts a new line when one doesn't fit.
struct BadgeFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, origin) in zip(subviews, arrange(subviews, width: bounds.width).origins) {
            view.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (origins, CGSize(width: widest, height: y + line))
    }
}
