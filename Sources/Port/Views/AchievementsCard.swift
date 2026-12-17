import SwiftUI

/// The achievements you got last, beside the ones nearest to getting.
struct AchievementsCard: View {
    @Environment(AppModel.self) private var model
    let latest: [Achievement]
    let next: [Achievement]
    let accent: GameAccent

    var body: some View {
        HStack(alignment: .top, spacing: 36) {
            if !latest.isEmpty {
                column("Latest", latest) { item in
                    Text([name(item), item.unlocked?.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · "))
                }
            }
            if !next.isEmpty {
                column("Up Next", next) { item in
                    if let progress = item.progress {
                        HStack(spacing: 8) {
                            Capsule().fill(.white.opacity(0.12)).frame(width: 90, height: 4)
                                .overlay(alignment: .leading) { Capsule().fill(accent.fill).frame(width: max(4, 90 * progress)) }
                            Text("\(Int(item.current)) of \(Int(item.goal))").monospacedDigit()
                        }
                    } else {
                        Text(["\(Int(item.players.rounded()))% of players have it", name(item)].compactMap { $0 }.joined(separator: " · "))
                    }
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func name(_ item: Achievement) -> String? { model.games.first { $0.id == item.game }?.name }

    private func column(_ title: String, _ items: [Achievement], @ViewBuilder _ line: @escaping (Achievement) -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
            ForEach(items) { item in
                Button { model.open(.achievements(game: item.game, name: name(item) ?? "Achievements", at: item.id)) } label: {
                    HStack(spacing: 12) {
                        Picture(url: item.image, side: 128, blur: 8)
                            .frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.system(size: 13, weight: .medium))
                            if item.unlocked == nil, !item.detail.isEmpty { Text(item.detail).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.7)) }
                            line(item).font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                        }
                        .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(item.detail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
