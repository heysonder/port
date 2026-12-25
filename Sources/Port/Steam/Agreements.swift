import Foundation

/// A license agreement a game asks its player to accept before it starts. Steam shows these in a window of its own
/// the first time Play is pressed; Port can show them instead and tell Steam the answer.
struct Agreement: Identifiable, Equatable {
    /// Steam's own name for it, such as "3240220_eula_0".
    let id: String
    let name: String
    let page: URL?
    /// Publishers revise them. Steam asks again when this is newer than what was accepted.
    let version: Int
}

enum Agreements {
    /// What each game asks for, read from Steam's cache once per run of Port. Reading it takes a moment.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [Int: [Agreement]] = [:]

    /// The agreements of `app`, in Steam's order. One with no version is left to Steam, which knows what to record for it.
    static func all(for app: Int) -> [Agreement] {
        guard StoreKind(of: app) == .steam else { return [] }
        lock.lock()
        defer { lock.unlock() }
        if let found = known[app] { return found }
        var found: [Agreement] = []
        if let list = Catalog.info(for: app)?.table("common")?.table("eulas") {
            for key in list.values.keys.sorted(by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) {
                guard let entry = list.table(key), let id = entry.string("id"), id.hasPrefix("\(app)_"),
                      id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }),   // it is written into Steam's settings as a key
                      let version = entry.number("version") else { continue }
                let page = entry.string("url").flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme ?? "") ? $0 : nil }
                found.append(Agreement(id: id, name: entry.string("name") ?? "License Agreement", page: page, version: Int(version)))
            }
        }
        known[app] = found
        return found
    }

    /// Those not accepted yet, or accepted in an older version.
    static func pending(for app: Int) -> [Agreement] {
        let all = all(for: app)
        guard !all.isEmpty else { return [] }
        let text = settings.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        return all.filter { VDF.value($0.id, in: text).flatMap { Int($0) } != $0.version }
    }

    private static var settings: URL? { GameDetails.account?.appendingPathComponent("config/localconfig.vdf") }

    /// Records the answer where Steam keeps it: under the game, in the signed-in account's settings. Steam reads that
    /// file when it starts and writes it when it quits, so this only holds while Steam isn't running.
    /// - Parameter copy: a copy of that file to write to instead, for trying this out.
    static func accept(_ agreements: [Agreement], for app: Int, in copy: URL? = nil) throws {
        guard let file = copy ?? settings else { throw CocoaError(.fileNoSuchFile) }
        var lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        let path = ["userlocalconfigstore", "software", "valve", "steam", "apps"]
        var stack: [String] = [], pendingKey: String?, appsEnd: Int?, appEnd: Int?
        var kept: [String: Int] = [:]   // lines that already hold one of these agreements
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "{" { stack.append((pendingKey ?? "").lowercased()); pendingKey = nil; continue }
            if trimmed == "}" {
                if stack == path { appsEnd = index } else if stack == path + [String(app)] { appEnd = index }
                if !stack.isEmpty { stack.removeLast() }
                continue
            }
            let words = trimmed.split(separator: "\"", omittingEmptySubsequences: false)
            guard words.count >= 3 else { continue }
            if words.count == 3 { pendingKey = String(words[1]) }   // a name alone: its table follows
            else if stack == path + [String(app)], agreements.contains(where: { $0.id == words[1] }) { kept[String(words[1])] = index }
        }
        guard let appsEnd else { throw CocoaError(.fileReadCorruptFile) }
        let tabs = String(repeating: "\t", count: path.count)   // how deep a game sits under "apps"
        func entry(_ agreement: Agreement) -> String { "\(tabs)\t\"\(agreement.id)\"\t\t\"\(agreement.version)\"" }
        var added: [String] = []
        for agreement in agreements {
            if let index = kept[agreement.id] { lines[index] = entry(agreement) } else { added.append(entry(agreement)) }
        }
        if let appEnd { lines.insert(contentsOf: added, at: appEnd) }
        else { lines.insert(contentsOf: ["\(tabs)\"\(app)\"", "\(tabs){"] + added + ["\(tabs)}"], at: appsEnd) }
        // What was there before stays beside it, once, in case Steam ever disagrees with what Port wrote.
        let before = file.deletingLastPathComponent().appendingPathComponent("localconfig.before-port.vdf")
        if !FileManager.default.fileExists(atPath: before.path) { try? FileManager.default.copyItem(at: file, to: before) }
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }
}
