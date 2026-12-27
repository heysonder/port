import Foundation

/// What a game left behind when it crashed: the dump Windows games write as they go down, and what it says in a few
/// lines that name no person, account or folder. The lines go in the report; the files themselves only leave the Mac
/// if their player attaches them.
struct CrashFiles: Sendable {
    let dump: URL
    /// What the dump says: what happened, where, and what was running there.
    let summary: [String]

    /// How old a dump can be and still be about the game that just closed.
    static let freshFor: TimeInterval = 3600

    /// The newest dump the game wrote lately, in its own folder, in the places Windows keeps a program's files, or
    /// with Steam's. Slow in a big game: not for the main thread.
    static func newest(for game: Game, now: Date = Date()) -> CrashFiles? {
        let users = Paths.drive.appendingPathComponent("users")
        let homes = (try? FileManager.default.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? []
        let places = [game.folder, Paths.steam.appendingPathComponent("dumps")] + homes.map { $0.appendingPathComponent("AppData") }
        var best: (URL, Date)?
        for place in places where place != Paths.steam {   // a game that isn't installed has Steam's folder for its own
            let files = FileManager.default.enumerator(at: place, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])
            while let file = files?.nextObject() as? URL {
                guard ["dmp", "mdmp"].contains(file.pathExtension.lowercased()),
                      let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let written = values.contentModificationDate, now.timeIntervalSince(written) < freshFor,
                      (values.fileSize ?? 0) > 32, written > (best?.1 ?? .distantPast) else { continue }
                best = (file, written)
            }
        }
        guard let dump = best?.0 else { return nil }
        return CrashFiles(dump: dump, summary: Minidump(at: dump)?.summary ?? [])
    }

    /// The dump, the few small files beside it, the engine's log and the report, in one archive that GitHub takes.
    /// The log has the home folder's name taken out; the dump is as the game wrote it.
    func archive(named name: String, report: String) -> URL? {
        let files = FileManager.default, reports = Paths.logs.appendingPathComponent("Reports")
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: " ")
        let folder = reports.appendingPathComponent("\(safe) crash"), zip = reports.appendingPathComponent("\(safe) crash.zip")
        try? files.removeItem(at: folder); try? files.removeItem(at: zip)
        guard (try? files.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        // A crash folder holds the dump and a note or two. A dump among a game's own files has no such company.
        let beside = (try? files.contentsOfDirectory(at: dump.deletingLastPathComponent(), includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for file in beside.count <= 8 ? beside : [dump] {
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 64 << 20 else { continue }
            try? files.copyItem(at: file, to: folder.appendingPathComponent(file.lastPathComponent))
        }
        if let log = try? String(contentsOf: Paths.logs.appendingPathComponent("steam.log"), encoding: .utf8) {
            let home = files.homeDirectoryForCurrentUser.path
            try? String(log.suffix(200_000)).replacingOccurrences(of: home, with: "~")
                .write(to: folder.appendingPathComponent("engine log.txt"), atomically: true, encoding: .utf8)
        }
        try? report.write(to: folder.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", folder.path, zip.path]
        guard (try? ditto.run()) != nil else { return nil }
        ditto.waitUntilExit()
        try? files.removeItem(at: folder)
        return ditto.terminationStatus == 0 ? zip : nil
    }
}

/// A Windows crash dump, read for the three things that say where a game fell over.
struct Minidump {
    private let data: Data
    private var modules: [(name: String, base: UInt64, size: UInt64)] = []
    private var code: UInt32 = 0, address: UInt64 = 0, facts: [UInt64] = [], thread: UInt32 = 0
    private var stack: Range<Int>?

    init?(at url: URL) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 32,
              data.prefix(4) == Data("MDMP".utf8) else { return nil }
        self.data = data
        let count = Int(u32(8)), directory = Int(u32(12))
        var threads = 0
        for entry in 0..<min(count, 64) {
            let at = directory + entry * 12, kind = u32(at), start = Int(u32(at + 8))
            switch kind {
            case 3: threads = start
            case 4:   // the programs and libraries that were loaded, each with where it sat
                for index in 0..<min(Int(u32(start)), 2000) {
                    let module = start + 4 + index * 108, name = Int(u32(module + 20)), length = Int(u32(name))
                    guard length > 0, length < 2048, name + 4 + length <= data.count else { continue }
                    let path = String(data: data.subdata(in: name + 4..<name + 4 + length), encoding: .utf16LittleEndian) ?? ""
                    let last = path.split(whereSeparator: { $0 == "\\" || $0 == "/" }).last.map(String.init) ?? path
                    modules.append((last, u64(module), UInt64(u32(module + 8))))
                }
            case 6:   // what went wrong, and in which thread
                thread = u32(start); code = u32(start + 8); address = u64(start + 24)
                facts = (0..<min(Int(u32(start + 32)), 15)).map { u64(start + 40 + $0 * 8) }
            default: break
            }
        }
        guard code != 0 else { return nil }
        if threads > 0 {
            for index in 0..<min(Int(u32(threads)), 4096) where u32(threads + 4 + index * 48) == thread {
                let at = threads + 4 + index * 48, length = Int(u32(at + 32)), start = Int(u32(at + 36))
                if start > 0, start + length <= data.count { stack = start..<start + min(length, 32 << 10) }
            }
        }
        // What the add-on noted of the engine's own libraries, which a Windows dump knows nothing of.
        let program = (modules.first?.name ?? "").lowercased()
        // They move at every start, so a note made after the dump is about a later run and says nothing of this one.
        let note = Paths.images.appendingPathComponent("\(program).txt")
        func written(_ file: URL) -> Date? { try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        let isOfThisRun = written(note).flatMap { made in written(url).map { made <= $0.addingTimeInterval(2) } } ?? false
        let noted = isOfThisRun ? (try? String(contentsOf: note, encoding: .utf8)) ?? "" : ""
        for line in noted.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2)
            if parts.count == 3, let base = UInt64(parts[0], radix: 16), let size = UInt64(parts[1], radix: 16) {
                modules.append((String(parts[2]), base, size))
            }
        }
    }

    private func u32(_ at: Int) -> UInt32 {
        guard at >= 0, at + 4 <= data.count else { return 0 }
        return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt32.self) }
    }

    private func u64(_ at: Int) -> UInt64 {
        guard at >= 0, at + 8 <= data.count else { return 0 }
        return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt64.self) }
    }

    /// "d3d12.dll+0x1a2b", or nil for an address in nothing that was loaded.
    private func place(_ address: UInt64) -> String? {
        modules.first { address > $0.base && address - $0.base < $0.size }   // a module's own start is not a place in it
            .map { "\($0.name)+0x\(String(address - $0.base, radix: 16))" }
    }

    private var what: String {
        let hex = String(code, radix: 16)
        switch code {
        case 0xc0000005:
            let how = facts.first == 1 ? "writing" : facts.first == 8 ? "running" : "reading"
            return "access violation \(how) 0x\(String(facts.count > 1 ? facts[1] : 0, radix: 16))"
        case 0xc000001d: return "illegal instruction"
        case 0xc00000fd: return "stack overflow"
        case 0xc0000409: return "the program stopped itself (fail fast)"
        case 0xc0000374: return "heap corruption"
        case 0xc0000094: return "division by zero"
        case 0x80000003: return "breakpoint"
        case 0x80000101: return "assertion in the engine"
        case 0xe06d7363: return "C++ exception nobody caught"
        default: return "exception \(hex)"
        }
    }

    var summary: [String] {
        var lines = ["Crash: \(what)", "At: \(place(address) ?? "0x\(String(address, radix: 16)), outside everything loaded")"]
        // Whatever on the crashed thread's stack points into something loaded: mostly who called whom, newest first.
        var seen: [String] = []
        if let stack {
            for at in stride(from: stack.lowerBound, to: stack.upperBound - 8, by: 8) where seen.count < 8 {
                if let found = place(u64(at)), !seen.contains(found) { seen.append(found) }
            }
        }
        if !seen.isEmpty { lines.append("Stack: \(seen.joined(separator: ", "))") }
        return lines
    }
}
