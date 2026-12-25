import Foundation

/// A game Battle.net sells: what it calls the game among its own files, and the word its launcher starts it by.
struct BattleNetProduct {
    /// The game's code in Battle.net's record. An install's own name begins with one of these too.
    let codes: [String]
    let name: String
    /// For `--exec="launch …"`. Capitals count.
    let launch: String

    /// Blizzard doesn't publish these. They are the ones other launchers have used for years (docs/ENGINEERING.md).
    static let all = [
        BattleNetProduct(codes: ["wow"], name: "World of Warcraft", launch: "WoW"),
        BattleNetProduct(codes: ["wow_classic"], name: "World of Warcraft Classic", launch: "WoW_wow_classic"),
        BattleNetProduct(codes: ["wow_classic_era"], name: "World of Warcraft Classic Era", launch: "WoW_wow_classic_era"),
        BattleNetProduct(codes: ["fenris"], name: "Diablo IV", launch: "Fen"),
        BattleNetProduct(codes: ["osi"], name: "Diablo II: Resurrected", launch: "OSI"),
        BattleNetProduct(codes: ["d3", "diablo3"], name: "Diablo III", launch: "D3"),
        BattleNetProduct(codes: ["d3cn"], name: "Diablo III", launch: "D3CN"),
        BattleNetProduct(codes: ["anbs"], name: "Diablo Immortal", launch: "ANBS"),
        BattleNetProduct(codes: ["pro", "prometheus"], name: "Overwatch 2", launch: "Pro"),
        BattleNetProduct(codes: ["hsb", "hs_beta"], name: "Hearthstone", launch: "WTCG"),
        BattleNetProduct(codes: ["hero", "heroes"], name: "Heroes of the Storm", launch: "Hero"),
        BattleNetProduct(codes: ["s1"], name: "StarCraft", launch: "S1"),
        BattleNetProduct(codes: ["s2"], name: "StarCraft II", launch: "S2"),
        BattleNetProduct(codes: ["w1"], name: "Warcraft: Orcs & Humans", launch: "W1"),
        BattleNetProduct(codes: ["w1r"], name: "Warcraft I: Remastered", launch: "W1R"),
        BattleNetProduct(codes: ["w2bn"], name: "Warcraft II: Battle.net Edition", launch: "W2BN"),
        BattleNetProduct(codes: ["w2r"], name: "Warcraft II: Remastered", launch: "W2R"),
        BattleNetProduct(codes: ["w3"], name: "Warcraft III: Reforged", launch: "W3"),
        BattleNetProduct(codes: ["gryphon"], name: "Warcraft Rumble", launch: "GRY"),
        BattleNetProduct(codes: ["rtro"], name: "Blizzard Arcade Collection", launch: "RTRO"),
        BattleNetProduct(codes: ["wlby"], name: "Crash Bandicoot 4: It's About Time", launch: "WLBY"),
        BattleNetProduct(codes: ["viper"], name: "Call of Duty: Black Ops 4", launch: "VIPR"),
        BattleNetProduct(codes: ["odin"], name: "Call of Duty: Modern Warfare", launch: "ODIN"),
        BattleNetProduct(codes: ["lazarus"], name: "Call of Duty: Modern Warfare 2 Campaign Remastered", launch: "LAZR"),
        BattleNetProduct(codes: ["zeus"], name: "Call of Duty: Black Ops Cold War", launch: "ZEUS"),
        BattleNetProduct(codes: ["fore"], name: "Call of Duty: Vanguard", launch: "FORE"),
        BattleNetProduct(codes: ["auks"], name: "Call of Duty: Modern Warfare II", launch: "AUKS"),
        BattleNetProduct(codes: ["codhq"], name: "Call of Duty", launch: "CODHQ"),
    ]

    /// By the game's code, or else by the install's name, which can have the language after it ("s2_enus").
    static func of(code: String, uid: String) -> BattleNetProduct? {
        let code = code.lowercased(), uid = uid.lowercased()
        func isLocale(_ rest: Substring) -> Bool { rest.count == 5 && rest.first == "_" && rest.dropFirst().allSatisfy(\.isLetter) }
        return all.first { $0.codes.contains(uid) } ?? all.first { $0.codes.contains(code) }
            ?? all.first { $0.codes.contains { uid.hasPrefix($0) && isLocale(uid.dropFirst($0.count)) } }
    }

    // MARK: What can't run

    /// Activision lists these as protected by Ricochet's driver, which goes into the Windows kernel. There is none here.
    private static let needDriver: Set<String> = ["Call of Duty", "Call of Duty: Modern Warfare II", "Call of Duty: Vanguard"]
    /// Of the same series, and not on that list. Assumed to be doubtful; nobody has tried them in Port.
    private static let doubtful: Set<String> = ["Call of Duty: Modern Warfare", "Call of Duty: Black Ops Cold War", "Call of Duty: Black Ops 4"]

    static func cantRun(_ name: String) -> Bool { needDriver.contains(name) }
    static func warning(about name: String) -> StoreWarning? {
        if cantRun(name) { return StoreWarning(title: "This one can't run in Port", detail: "Its anti-cheat is made for Windows alone, and the game stops without it.") }
        if doubtful.contains(name) { return StoreWarning(title: "This one may not run in Port", detail: "Call of Duty's anti-cheat is made for Windows, and this one hasn't been tried.") }
        return nil
    }
}

/// A game in Battle.net's record of this cellar.
struct BattleNetInstall: Equatable {
    /// What Battle.net calls this copy of it. A test version of a game beside the game itself has its own.
    let uid: String
    let code: String
    /// As Windows sees it, with either kind of slash.
    let path: String
    var isInstalled = false
    var isPlayable = false
    var version = ""
    /// Bytes to fetch in all, and still to come, while it is being installed or updated.
    var toDownload: Int64 = 0
    var remaining: Int64 = 0

    var product: BattleNetProduct? { .of(code: code, uid: uid) }
    /// One that isn't in the list goes by its folder's name.
    var name: String { product?.name ?? path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? uid }

    /// The folder on this Mac.
    var folder: URL? {
        guard path.count > 2, path.dropFirst().first == ":" else { return nil }
        let rest = path.dropFirst(2).replacingOccurrences(of: "\\", with: "/").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !rest.isEmpty, !rest.split(separator: "/").contains(".."),
              let root = Drives.all.first(where: { $0.letter == path.prefix(2).uppercased() })?.root else { return nil }
        return URL(fileURLWithPath: root, isDirectory: true).appendingPathComponent(rest, isDirectory: true)
    }
}

/// What is installed, from the record Battle.net's helper keeps for itself (`product.db`). It has every game with its
/// folder and state in one file, wherever the game was put; the notes in each game's own folder can only be read once
/// the folder is known, and the registry's list has neither the codes nor what is being downloaded.
enum BattleNetLibrary {
    static let numbers = StoreNumbers(.battleNet, keptIn: Paths.home.appendingPathComponent("Settings/BattleNet.json"))

    private static let lock = NSLock()
    nonisolated(unsafe) private static var remembered: (file: String, changed: Date, installs: [BattleNetInstall])?
    nonisolated(unsafe) private static var sizes: [String: Int64] = [:]

    /// Read again only when it has changed: the library is looked at every few seconds.
    static func installs() -> [BattleNetInstall] {
        let file = BattleNetProgram.agent.appendingPathComponent("product.db")
        guard let changed = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date else { return [] }
        let known = lock.withLock { remembered }.flatMap { $0.file == file.path ? $0 : nil }   // each engine has its own
        if let known, known.changed == changed { return known.installs }
        guard let data = try? Data(contentsOf: file), let found = read(data) else { return known?.installs ?? [] }   // being written right now
        lock.withLock { remembered = (file.path, changed, found) }
        return found
    }

    static func install(_ id: Int) -> BattleNetInstall? {
        guard let uid = numbers.name(for: id) else { return nil }
        return installs().first { $0.uid == uid }
    }

    static func games() -> [Game] {
        installs().compactMap { install in
            guard install.isInstalled || install.isPlayable || install.toDownload > 0,
                  let folder = install.folder, FileManager.default.fileExists(atPath: folder.path) else { return nil }
            let id = numbers.number(for: install.uid)
            // Not playable means that it is on its way, or that an update has to be finished before it will start.
            // In the words of Steam's records: 4 is installed, 1026 is an update that has been started.
            guard install.isPlayable else {
                return Game(id: id, name: install.name, folder: folder, sizeOnDisk: 0, stateFlags: 1026, bytesToDownload: install.toDownload,
                            bytesDownloaded: max(0, install.toDownload - install.remaining))
            }
            return Game(id: id, name: install.name, folder: folder, sizeOnDisk: size(of: install, in: folder), stateFlags: 4, bytesToDownload: 0, bytesDownloaded: 0)
        }
    }

    /// Battle.net doesn't write down a game's size. Counted once for each version, since that means looking at every file.
    private static func size(of install: BattleNetInstall, in folder: URL) -> Int64 {
        let key = "\(folder.path) \(install.version)"
        if let known = lock.withLock({ sizes[key] }) { return known }
        var total: Int64 = 0
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
        while let file = files?.nextObject() as? URL {
            total += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
        }
        lock.withLock { sizes[key] = total }
        return total
    }

    /// The program with the game's icon in it: the one named after the game, or its launcher, or whichever is there.
    static func program(of install: BattleNetInstall) -> URL? {
        guard let folder = install.folder else { return nil }
        let programs = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "exe" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        func named(_ test: (String) -> Bool) -> URL? { programs.first { test($0.deletingPathExtension().lastPathComponent.lowercased()) } }
        let name = install.name.lowercased()
        return named { $0 == name } ?? named { $0.hasPrefix(name) } ?? named { $0.contains("launcher") }
            ?? named { name in !["crash", "error", "report", "uninstall", "repair"].contains { name.contains($0) } }
    }

    // MARK: Reading the record

    /// Nil when it isn't one. The fields' numbers are those the readers in Lutris and bnetlauncher go by; Blizzard
    /// doesn't publish the format, so whatever isn't known is passed over.
    static func read(_ data: Data) -> [BattleNetInstall]? {
        guard let record = Message(data) else { return nil }
        return record.messages(1).compactMap { entry -> BattleNetInstall? in
            guard let uid = entry.text(1), !uid.isEmpty, let code = entry.text(2), let path = entry.message(3)?.text(1), !path.isEmpty,
                  !["agent", "agent_beta", "bna", "battle.net"].contains(code.lowercased()) else { return nil }   // Battle.net itself
            var install = BattleNetInstall(uid: uid, code: code, path: path)
            let state = entry.message(4), progress = state?.message(4)
            if let base = state?.message(1) {
                install.isInstalled = base.number(1) == 1
                install.isPlayable = base.number(2) == 1
                install.version = base.text(7) ?? ""
            }
            install.toDownload = progress?.number(4).map { Int64(clamping: $0) } ?? 0
            install.remaining = progress?.number(5).map { Int64(clamping: $0) } ?? 0
            return install
        }
    }

    /// Just enough of Protocol Buffers: numbered fields, each a number or a run of bytes that may be a message itself.
    struct Message {
        private enum Value { case number(UInt64), bytes(Data) }
        private var fields: [(field: UInt64, value: Value)] = []

        init?(_ data: Data) {
            var rest = data[...]
            func number() -> UInt64? {
                var value: UInt64 = 0, shift: UInt64 = 0
                while let byte = rest.popFirst() {
                    value |= UInt64(byte & 0x7F) << shift
                    if byte < 0x80 { return value }
                    shift += 7
                    if shift > 63 { return nil }
                }
                return nil
            }
            func bytes(_ count: UInt64) -> Data? {
                guard count <= UInt64(rest.count) else { return nil }
                defer { rest = rest.dropFirst(Int(count)) }
                return Data(rest.prefix(Int(count)))
            }
            while !rest.isEmpty {
                guard let key = number(), key >> 3 > 0 else { return nil }
                switch key & 7 {
                case 0: guard let value = number() else { return nil }; fields.append((key >> 3, .number(value)))
                case 1: guard bytes(8) != nil else { return nil }   // fractions, which nothing here needs
                case 2: guard let count = number(), let value = bytes(count) else { return nil }; fields.append((key >> 3, .bytes(value)))
                case 5: guard bytes(4) != nil else { return nil }
                default: return nil
                }
            }
        }

        private func data(_ field: UInt64) -> [Data] {
            fields.compactMap { if $0.field == field, case .bytes(let data) = $0.value { data } else { nil } }
        }
        func number(_ field: UInt64) -> UInt64? {
            fields.last { $0.field == field }.flatMap { if case .number(let value) = $0.value { value } else { nil } }
        }
        func text(_ field: UInt64) -> String? { data(field).last.flatMap { String(data: $0, encoding: .utf8) } }
        func messages(_ field: UInt64) -> [Message] { data(field).compactMap(Message.init) }
        func message(_ field: UInt64) -> Message? { messages(field).last }
    }
}
