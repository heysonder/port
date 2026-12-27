import Foundation

/// Someone on the friends list, as the running Steam knows them now.
struct Friend: Identifiable, Equatable, Sendable {
    /// Steam's numbers for what a friend is doing.
    enum Status: Int, Sendable {
        case offline, online, busy, away, snooze, lookingToTrade, lookingToPlay, invisible

        var isOnline: Bool { self != .offline && self != .invisible }

        var title: String {
            switch self {
            case .offline, .invisible: "Offline"
            case .online: "Online"
            case .busy: "Busy"
            case .away: "Away"
            case .snooze: "Snoozing"
            case .lookingToTrade: "Looking to trade"
            case .lookingToPlay: "Looking to play"
            }
        }
    }

    /// The 64-bit Steam ID.
    let id: UInt64
    /// Your nickname for them, where you gave one.
    let name: String
    let status: Status
    /// In a game of any kind, one from outside Steam too.
    let isPlaying: Bool
    /// The app ID of a Steam game being played.
    let game: Int?
    var gameName: String?
    var avatar: URL?

    var profile: URL? { URL(string: "https://steamcommunity.com/profiles/\(id)") }

    /// What stands under the name.
    var line: String {
        if isPlaying { return gameName.map { "Playing \($0)" } ?? "In a game" }
        return status.title
    }
}

/// Who is online, asked of the Steam that Port runs.
///
/// Steam for Windows is running and signed in, so it already knows. `port-friends.exe` (engine/friends) is run inside the
/// engine for a moment, asks Steam as a game would, and prints the list. Nothing is asked of Steam's servers, and
/// there is no key to get or sign-in to do, which Steam's web interface would want from everyone.
enum Friends {
    struct List: Equatable, Sendable {
        /// Those who are online: in a game first, then by name.
        var online: [Friend]
        var offline: Int
        /// Steam is running but signed out, so what it knows of its friends is as old as that.
        var isSignedOut = false

        var isEmpty: Bool { !isSignedOut && online.isEmpty && offline == 0 }
    }

    /// The little program, when the app was built with one.
    static var helper: URL? { Bundle.main.url(forResource: "port-friends", withExtension: "exe") }

    /// Stands in for Steam's answer, for a picture of the interface (`Snapshot`).
    nonisolated(unsafe) static var preview: List?

    /// The list last read, so that coming back to Home shows it at once.
    static var latest: List? {
        get { lock.withLock { kept } }
        set { lock.withLock { kept = newValue } }
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var kept: List?
    nonisolated(unsafe) private static var names: [Int: String] = [:]

    /// Asks Steam. Nil when it can't say, as when no Steam is running.
    /// Only for when Steam is running: starting a program in an engine at rest would start the whole engine.
    /// - Parameter known: names of games Port has already, by app ID. The rest are asked of the store, once.
    static func load(known: [Int: String]) async -> List? {
        if let preview { return preview }
        guard let helper, let text = await run(helper), var found = parse(text) else { latest = nil; return nil }
        let avatars = await Task.detached(priority: .utility) { readAvatars() }.value
        var named = lock.withLock { names }.merging(known) { _, new in new }
        let unnamed = Set(found.online.compactMap(\.game)).subtracting(named.keys)
        if !unnamed.isEmpty {
            for game in await Store.games(Array(unnamed), filtered: false) { named[game.id] = game.name }
            lock.withLock { names = named }
        }
        for index in found.online.indices {
            found.online[index].gameName = found.online[index].game.flatMap { named[$0] }
            found.online[index].avatar = avatars[UInt32(truncatingIfNeeded: found.online[index].id)]
        }
        latest = found
        return found
    }

    /// What port-friends.exe printed, made a list. Nil when it printed nothing of use.
    static func parse(_ text: String) -> List? {
        var online: [Friend] = [], offline = 0, signedIn: Bool?
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false)
            guard fields.count == 5 else { continue }
            if fields[0] == "me" { signedIn = fields[2] == "1" }
            guard fields[0] == "friend", let id = UInt64(fields[1]), let status = Int(fields[2]).flatMap(Friend.Status.init), let game = UInt64(fields[3]) else { continue }
            guard status.isOnline else { offline += 1; continue }
            // Steam's game ID: the app in the low 24 bits, then what kind it is. 0 is a game from Steam; the others
            // are mods and games added by hand, which have no page to name them from.
            let app = (game >> 24) & 0xff == 0 ? Int(game & 0xff_ffff) : 0
            online.append(Friend(id: id, name: String(fields[4]), status: status, isPlaying: game != 0, game: app > 0 ? app : nil))
        }
        guard let signedIn else { return nil }
        guard signedIn else { return List(online: [], offline: 0, isSignedOut: true) }
        online.sort { first, second in
            if first.isPlaying != second.isPlaying { return first.isPlaying }
            let active = (first.status == .online || first.status.rawValue > 4, second.status == .online || second.status.rawValue > 4)
            if active.0 != active.1 { return active.0 }
            return first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
        }
        return List(online: online, offline: offline)
    }

    private static func run(_ helper: URL) async -> String? {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = Paths.wine
            process.arguments = [helper.path]
            process.environment = Engine.environment(hidden: true)
            process.currentDirectoryURL = Paths.steam
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            // It answers in under a second. One that hasn't in ten never will.
            let giveUp = DispatchWorkItem { process.terminate() }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 10, execute: giveUp)
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            giveUp.cancel()
            return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
        }.value
    }

    // MARK: Pictures

    nonisolated(unsafe) private static var avatars: (read: Date, found: [UInt32: URL]) = (.distantPast, [:])

    /// Each friend's picture, by the account half of their Steam ID. Steam notes the picture's name beside every
    /// friend in the account's settings file, and the picture itself is on Steam's picture server under that name.
    private static func readAvatars() -> [UInt32: URL] {
        guard let file = GameDetails.account?.appendingPathComponent("config/localconfig.vdf"),
              let written = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date else { return [:] }
        let known = lock.withLock { avatars }
        if known.read == written { return known.found }
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return known.found }
        let found = avatars(in: text)
        lock.withLock { avatars = (written, found) }
        return found
    }

    /// Reads the "friends" part of Steam's settings file: a block for each account, with its "avatar" inside.
    static func avatars(in text: String) -> [UInt32: URL] {
        var found: [UInt32: URL] = [:], depth = 0, inside: Int?, account: UInt32?, last: Substring?
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
            let trimmed = line.drop { $0 == "\t" || $0 == " " }
            if trimmed.hasPrefix("{") {
                depth += 1
                if inside == nil, last?.lowercased() == "friends" { inside = depth }
                else if let inside, depth == inside + 1 { account = last.flatMap { UInt32($0) } }
            } else if trimmed.hasPrefix("}") {
                if let start = inside, depth == start { return found }   // the end of "friends"
                if let start = inside, depth == start + 1 { account = nil }
                depth -= 1
            } else if parts.count >= 2 {
                last = parts[1]
                if let start = inside, depth == start + 1, let account, parts.count >= 4, parts[1] == "avatar",
                   parts[3].count == 40, parts[3].contains(where: { $0 != "0" }) {   // all zeros: no picture chosen
                    found[account] = URL(string: "https://avatars.steamstatic.com/\(parts[3])_full.jpg")
                }
            }
        }
        return found
    }
}

/// What Steam's website says of a friend to anyone: what they played in the last two weeks. Only for a profile its
/// owner has left open. The whole list of someone's games is shown to nobody who isn't signed in.
struct FriendProfile: Equatable, Sendable {
    struct Played: Identifiable, Equatable, Sendable {
        /// The app ID.
        let id: Int
        let name: String
        /// Hours in the last two weeks, and in all.
        let recent: Double
        let total: Double
        let picture: URL?
    }

    /// The owner keeps it to themselves, or to their friends, which Port isn't signed in as.
    var isPrivate = false
    /// Such as "April 3, 2010".
    var memberSince: String?
    var played: [Played] = []

    /// Stands in for the website's answer, for a picture of the interface (`Snapshot`).
    nonisolated(unsafe) static var preview: FriendProfile?

    /// Nil when Steam's website couldn't be reached.
    static func load(for friend: UInt64) async -> FriendProfile? {
        if let preview { return preview }
        guard let url = URL(string: "https://steamcommunity.com/profiles/\(friend)/?xml=1"),
              let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)) else { return nil }
        return parse(String(decoding: data, as: UTF8.self))
    }

    static func parse(_ page: String) -> FriendProfile? {
        guard page.contains("<profile>") else { return nil }
        var profile = FriendProfile()
        profile.isPrivate = value("privacyState", in: page) != "public"
        profile.memberSince = value("memberSince", in: page)
        for part in page.components(separatedBy: "<mostPlayedGame>").dropFirst() {
            let game = part.components(separatedBy: "</mostPlayedGame>")[0]
            guard let name = value("gameName", in: game), let link = value("gameLink", in: game),
                  let id = link.split(separator: "/").last.flatMap({ Int($0) }) else { continue }
            func hours(_ tag: String) -> Double { value(tag, in: game).flatMap { Double($0.replacingOccurrences(of: ",", with: "")) } ?? 0 }
            profile.played.append(Played(id: id, name: name, recent: hours("hoursPlayed"), total: hours("hoursOnRecord"),
                                         picture: URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/header.jpg")))
        }
        return profile
    }

    /// What stands between <tag> and </tag>, without the wrapping the page puts around text.
    private static func value(_ tag: String, in text: String) -> String? {
        guard let start = text.range(of: "<\(tag)>"), let end = text.range(of: "</\(tag)>", range: start.upperBound..<text.endIndex) else { return nil }
        var found = String(text[start.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        if found.hasPrefix("<![CDATA["), found.hasSuffix("]]>") { found = String(found.dropFirst(9).dropLast(3)) }
        return found.isEmpty ? nil : found
    }
}
