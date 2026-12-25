import Foundation

/// When games were played. Steam notes each start and end in a log, so this goes back to before Port kept track. For
/// games from other stores Port keeps a log of its own.
struct PlayTime: Equatable {
    struct Day: Equatable, Identifiable {
        let start: Date
        /// Seconds played, by game.
        var games: [Int: Double] = [:]
        var total: Double { games.values.reduce(0, +) }
        var id: Date { start }
    }

    /// The last seven days, today last.
    let days: [Day]
    /// Seconds in the seven days before those.
    let before: Double

    var total: Double { days.reduce(0) { $0 + $1.total } }
    /// Most played first.
    var games: [(id: Int, seconds: Double)] {
        days.reduce(into: [Int: Double]()) { $0.merge($1.games, uniquingKeysWith: +) }.map { ($0.key, $0.value) }
            .sorted { ($0.1, $0.0) > ($1.1, $1.0) }
    }

    /// - Parameter open: games running now, whose time is still counting.
    static func thisWeek(open: Set<Int>, now: Date = .now) -> PlayTime {
        let logs = Paths.steam.appendingPathComponent("logs")
        let text = ["gameprocess_log.previous.txt", "gameprocess_log.txt"]
            .compactMap { try? Data(contentsOf: logs.appendingPathComponent($0)) }.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n")
        return week(of: sessions(in: text, open: open, now: now) + PlayLog.sessions(), now: now)
    }

    /// A game can be several programs, which Steam follows one by one: it is open from the first until the last is gone.
    static func sessions(in log: String, open: Set<Int>, now: Date) -> [(game: Int, from: Date, to: Date)] {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var sessions: [(game: Int, from: Date, to: Date)] = [], running: [Int: (from: Date, programs: Set<Substring>)] = [:], last: Date?
        func endAll(at end: Date?) {   // Steam was closed, or crashed, without saying when the game went
            if let end { for (game, entry) in running { sessions.append((game, entry.from, max(entry.from, end))) } }
            running = [:]
        }
        for line in log.split(whereSeparator: \.isNewline) {
            guard let match = line.prefixMatch(of: /\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)\] (.*)/), let time = format.date(from: String(match.1)) else { continue }
            if match.2.hasPrefix("Client version") { endAll(at: last) }
            last = time
            if let start = match.2.prefixMatch(of: /AppID (\d+) adding PID (\d+)/), let game = Int(start.1) {
                running[game, default: (time, [])].programs.insert(start.2)
            } else if let end = match.2.prefixMatch(of: /AppID (\d+) no longer tracking PID (\d+)/), let game = Int(end.1), var entry = running[game] {
                entry.programs.remove(end.2)
                running[game] = entry
                if entry.programs.isEmpty { sessions.append((game, entry.from, time)); running[game] = nil }
            }
        }
        for game in open { if let entry = running.removeValue(forKey: game) { sessions.append((game, entry.from, now)) } }
        endAll(at: last)
        return sessions
    }

    static func week(of sessions: [(game: Int, from: Date, to: Date)], now: Date) -> PlayTime {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
        func shared(_ session: (game: Int, from: Date, to: Date), _ from: Date, _ to: Date) -> Double {
            max(0, min(session.to, to).timeIntervalSince(max(session.from, from)))
        }
        let days = (-6...0).map { offset in
            var found = Day(start: day(offset))
            for session in sessions {
                let seconds = shared(session, day(offset), day(offset + 1))
                if seconds > 0 { found.games[session.game, default: 0] += seconds }
            }
            return found
        }
        return PlayTime(days: days, before: sessions.reduce(0) { $0 + shared($1, day(-13), day(-6)) })
    }

    static func label(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
    }
}
