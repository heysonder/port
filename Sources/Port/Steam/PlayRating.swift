import Foundation

/// How well a game runs in Port, best first.
enum PlayRating: String, Codable, CaseIterable {
    case excellent, great, good, okay, rough

    var title: String { rawValue.capitalized }

    /// The least a game has to manage: on average, and in the slowest hundredth of its frames, which is what makes a
    /// high average feel uneven.
    var needs: (fps: Double, slowest: Double) {
        switch self {
        case .excellent: (100, 60)
        case .great: (75, 40)
        case .good: (55, 30)   // a game that holds 60 never measures exactly 60
        case .okay: (30, 15)
        case .rough: (0, 0)
        }
    }

    var meaning: String {
        switch self {
        case .excellent: "100 fps or more, and smooth the whole time."
        case .great: "Well over 60 fps, with small dips at most."
        case .good: "About 60 fps, which most games are made for."
        case .okay: "Playable from 30 fps, but you'll notice it isn't smooth."
        case .rough: "Slow, or stopping often enough to get in the way."
        }
    }

    /// Both have to be good enough. Freezing a lot costs a step on top.
    init(fps: Double, slowest: Double, freezesPerMinute: Double) {
        let all = Self.allCases
        let earned = all.firstIndex { fps >= $0.needs.fps && slowest >= $0.needs.slowest } ?? all.count - 1
        self = all[min(earned + (freezesPerMinute > 3 ? 1 : 0), all.count - 1)]
    }
}

/// What the engine measured while a game was played: the last few hours, without the start, when it is loading.
struct PlayReport: Equatable {
    let minutes: Int
    let fps: Double
    let slowest: Double
    let freezes: Int

    var rating: PlayRating { PlayRating(fps: fps, slowest: slowest, freezesPerMinute: Double(freezes) / Double(minutes)) }

    static func load(for id: Int) -> PlayReport? {
        guard let text = try? String(contentsOf: Paths.sessions.appendingPathComponent("\(id).txt"), encoding: .utf8) else { return nil }
        // Each line is about 15 seconds: when, seconds, frames, freezes, longest freeze in ms, slowest hundredth in fps,
        // seconds into the session.
        let rows = text.split(separator: "\n").map { $0.split(separator: " ").compactMap { Double($0) } }
            .filter { $0.count == 7 && $0[6] >= 30 }.suffix(720)
        let seconds = rows.reduce(0) { $0 + $1[1] }
        guard rows.count >= 4, seconds > 0 else { return nil }
        return PlayReport(minutes: max(1, Int((seconds / 60).rounded())), fps: rows.reduce(0) { $0 + $1[2] } / seconds,
                          slowest: rows.reduce(0) { $0 + $1[5] } / Double(rows.count),
                          freezes: Int(rows.reduce(0) { $0 + $1[3] }))
    }
}
