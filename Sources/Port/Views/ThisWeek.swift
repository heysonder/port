import SwiftUI

/// How long you played in the last seven days: the total, each day, and which games.
struct ThisWeek: View {
    @Environment(AppModel.self) private var model
    let time: PlayTime
    let accent: GameAccent
    @State private var pointedAt: PlayTime.Day?
    /// The colour of each game that was some day's most played. A day's bar wears its game's; Home's own until it is found.
    @State private var accents: [Int: GameAccent] = [:]

    /// The game a day was mostly spent in.
    private func top(of day: PlayTime.Day) -> Int? { day.games.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key }
    private var topGames: [Int] { Set(time.days.compactMap(top)).sorted() }

    private func name(_ id: Int) -> String? {
        model.games.first { $0.id == id }?.name ?? model.catalog?.games.first { $0.id == id }?.name
    }

    private var comparison: String? {
        let change = time.total - time.before
        if abs(change) < 300 { return "About the same as the week before" }
        return "\(PlayTime.label(abs(change))) \(change > 0 ? "more" : "less") than the week before"
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 32) {
                total.frame(width: 170, alignment: .leading)
                bars.frame(minWidth: 230)
                VStack(alignment: .leading, spacing: 11) { games }.frame(width: 200, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 20) {   // a small window
                HStack(spacing: 24) {
                    total.frame(width: 150, alignment: .leading)
                    bars.frame(minWidth: 210)
                }
                HStack(spacing: 20) { games }
            }
        }
        .padding(22)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .task(id: topGames) {
            for game in topGames {
                if let known = GameAccent.known[game] { accents[game] = known; continue }
                let found = await GameAccent.load(for: game)
                if Task.isCancelled { return }
                if found != GameAccent.plain { accents[game] = found }
            }
        }
    }

    private var total: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(PlayTime.label(pointedAt?.total ?? time.total)).font(.system(size: 26, weight: .bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(pointedAt.map { $0.start.formatted(.dateTime.weekday(.wide).month().day()) } ?? comparison ?? "")
                .font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(2, reservesSpace: true)   // so pointing at a day moves nothing
        }
    }

    private var games: some View {
        ForEach(time.games.filter { $0.seconds >= 60 }.prefix(3), id: \.id) { game in row(game.id, game.seconds) }
    }

    private var bars: some View {
        let most = max(time.days.map(\.total).max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(time.days) { day in
                VStack(spacing: 7) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(day.total < 60 ? AnyShapeStyle(Color.white.opacity(0.1)) : AnyShapeStyle((top(of: day).flatMap { accents[$0] } ?? accent).fill.opacity(pointedAt == nil || pointedAt == day ? 1 : 0.4)))
                        .frame(maxWidth: 24)
                        .frame(height: day.total < 60 ? 4 : max(8, 78 * day.total / most))
                    Text(day.start.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.system(size: 10.5, weight: day == time.days.last ? .semibold : .regular))
                        .lineLimit(1).fixedSize()
                        .foregroundStyle(day == time.days.last ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.dim))
                }
                .frame(maxWidth: 44, maxHeight: .infinity, alignment: .bottom)
                .contentShape(Rectangle())
                .onHover { pointedAt = $0 ? day : pointedAt == day ? nil : pointedAt }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(day.start.formatted(.dateTime.weekday(.wide))), \(PlayTime.label(day.total))")
            }
        }
        .frame(height: 100).frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.12), value: pointedAt)
    }

    private func row(_ id: Int, _ seconds: Double) -> some View {
        HStack(spacing: 10) {
            Picture(key: "icon \(id) week \(model.iconsMade)", contentMode: .fit, blur: 6, load: {
                await Task.detached(priority: .utility) { GameShortcuts.icon(for: id, side: 96) }.value
            }, missing: { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.raised) })
            .frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(name(id) ?? "Another game").font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                Text(PlayTime.label(seconds)).font(.system(size: 11.5)).foregroundStyle(Theme.dim).monospacedDigit()
            }
        }
    }
}
