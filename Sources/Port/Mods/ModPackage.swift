import Foundation

/// What somebody downloaded: the mod's own file, an archive with it inside, or the folder an archive was unpacked to.
/// Nothing in it is ever run, and nothing but the kinds of file asked for is taken out.
struct ModPackage {
    /// The download's name without its ending, which is often the only place the mod's name is.
    let name: String
    /// What was chosen.
    let source: URL
    let files: [URL]
    /// Everything in the download, wanted or not, each as the folders it is in and its name.
    let contents: [[String]]
    /// Where an archive was unpacked, to be deleted afterwards.
    private let scratch: URL?

    static let archives: Set<String> = ["zip", "7z", "rar"]
    private static let scripts: Set<String> = ["bat", "cmd", "ps1", "exe", "msi", "vbs"]

    /// - Parameter kinds: the endings of the files wanted, in lower case; empty for any that isn't a Windows program.
    init(_ source: URL, kinds: Set<String>) throws {
        self.source = source
        func isWanted(_ name: String) -> Bool {
            let ending = (name as NSString).pathExtension.lowercased()
            return kinds.isEmpty ? !Self.scripts.contains(ending) && ending != "dll" : kinds.contains(ending)
        }
        let ending = source.pathExtension.lowercased()
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isFolder) else {
            throw ModProblem("“\(source.lastPathComponent)” isn’t there any more.")
        }
        name = isFolder.boolValue ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
        if isFolder.boolValue {
            scratch = nil
            let all = Self.contents(of: source)
            files = all.filter { isWanted($0.path) }
            contents = all.map { Self.parts(of: $0, in: source.deletingLastPathComponent()) }
            if files.isEmpty { throw Self.nothing(kinds, in: source, among: all.map(\.path)) }
        } else if kinds.contains(ending) {
            scratch = nil
            files = [source]
            contents = [[source.lastPathComponent]]
        } else if Self.archives.contains(ending) {
            // macOS's own bsdtar reads all three kinds, and doesn't write outside the folder it is given.
            let listed = Shell.output("/usr/bin/bsdtar", ["-tf", source.path]).split(whereSeparator: \.isNewline).map(String.init)
            guard !listed.isEmpty else { throw ModProblem("Port couldn’t open “\(source.lastPathComponent)”. It may be damaged, or not fully downloaded.") }
            guard listed.contains(where: { !$0.hasSuffix("/") && isWanted($0) }) else { throw Self.nothing(kinds, in: source, among: listed) }
            let folder = Paths.scratch.appendingPathComponent("mod-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let eitherCase = { (ending: String) in ending.map { $0.isLetter ? "[\($0)\($0.uppercased())]" : String($0) }.joined() }
            // Only the kinds that are in it: bsdtar counts one it doesn't find as a failure.
            let present = kinds.filter { kind in listed.contains { ($0 as NSString).pathExtension.lowercased() == kind } }
            let choice = kinds.isEmpty ? (Self.scripts.union(["dll"])).flatMap { ["--exclude", "*." + eitherCase($0)] } : present.flatMap { ["--include", "*." + eitherCase($0)] }
            let unpack = Shell.process(URL(fileURLWithPath: "/usr/bin/bsdtar"), ["-xf", source.path, "-C", folder.path] + choice)
            var unpacked = false
            do { try unpack.run(); unpack.waitUntilExit(); unpacked = unpack.terminationStatus == 0 } catch {}
            let found = Self.contents(of: folder).filter { isWanted($0.path) }
            guard unpacked, !found.isEmpty else {
                try? FileManager.default.removeItem(at: folder)
                throw ModProblem("Port couldn’t unpack “\(source.lastPathComponent)”. It may be damaged, locked with a password, or too big for the space left on this Mac.")
            }
            scratch = folder
            files = found
            contents = listed.map { $0.split(separator: "/").map(String.init).filter { $0 != "." } }
        } else {
            throw ModProblem("Port can’t add a .\(ending) file. Choose \(kinds.isEmpty ? "the" : "a \(Self.list(kinds)) file, or the") .zip, .7z or .rar it came in.")
        }
    }

    func cleanUp() { if let scratch { try? FileManager.default.removeItem(at: scratch) } }

    /// Where a file is in the download, as the folders it is in and its name. A folder that was chosen counts too: it may
    /// be the one the archive had at its top.
    func path(of file: URL) -> [String] { Self.parts(of: file, in: scratch ?? source.deletingLastPathComponent()) }

    private static func parts(of file: URL, in folder: URL) -> [String] {
        Array(file.standardizedFileURL.resolvingSymlinksInPath().pathComponents.dropFirst(folder.standardizedFileURL.resolvingSymlinksInPath().pathComponents.count))
    }

    private static func list(_ kinds: Set<String>) -> String { kinds.sorted().map { "." + $0 }.joined(separator: " or ") }

    /// The ordinary files in a folder, however deep. Links are left out: one could point anywhere on the Mac.
    private static func contents(of folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey]
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])?.allObjects as? [URL] ?? []
        return all.filter { (try? $0.resourceValues(forKeys: Set(keys)))?.isRegularFile == true && !$0.path.contains("/__MACOSX/") }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func nothing(_ kinds: Set<String>, in source: URL, among names: [String]) -> ModProblem {
        let hasScript = names.contains { scripts.contains(($0 as NSString).pathExtension.lowercased()) }
        return ModProblem("There’s no \(kinds.isEmpty ? "mod" : list(kinds) + " file") in “\(source.lastPathComponent)”." + (hasScript ? " It installs itself with a Windows program, which Port doesn’t run." : ""))
    }
}
