import Foundation

/// What somebody downloaded: the mod's own file, an archive with it inside, or the folder an archive was unpacked to.
/// Nothing in it is ever run, and nothing but the kind of file asked for is taken out.
struct ModPackage {
    /// The download's name without its ending, which is often the only place the mod's name is.
    let name: String
    let files: [URL]
    /// Where an archive was unpacked, to be deleted afterwards.
    private let scratch: URL?

    static let archives: Set<String> = ["zip", "7z", "rar"]
    private static let scripts: Set<String> = ["bat", "cmd", "ps1", "exe", "msi", "vbs"]

    /// - Parameter kind: the ending of the files wanted, in lower case.
    init(_ source: URL, kind: String) throws {
        let ending = source.pathExtension.lowercased()
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isFolder) else {
            throw ModProblem("“\(source.lastPathComponent)” isn’t there any more.")
        }
        name = isFolder.boolValue ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
        if isFolder.boolValue {
            scratch = nil
            let all = Self.contents(of: source)
            files = all.filter { $0.pathExtension.lowercased() == kind }
            if files.isEmpty { throw Self.nothing(kind, in: source, among: all.map(\.path)) }
        } else if ending == kind {
            scratch = nil
            files = [source]
        } else if Self.archives.contains(ending) {
            // macOS's own bsdtar reads all three kinds, and doesn't write outside the folder it is given.
            let listed = Shell.output("/usr/bin/bsdtar", ["-tf", source.path]).split(whereSeparator: \.isNewline).map(String.init)
            guard !listed.isEmpty else { throw ModProblem("Port couldn’t open “\(source.lastPathComponent)”. It may be damaged, or not fully downloaded.") }
            guard listed.contains(where: { $0.lowercased().hasSuffix("." + kind) }) else { throw Self.nothing(kind, in: source, among: listed) }
            let folder = Paths.scratch.appendingPathComponent("mod-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let eitherCase = kind.map { $0.isLetter ? "[\($0)\($0.uppercased())]" : String($0) }.joined()
            let unpack = Shell.process(URL(fileURLWithPath: "/usr/bin/bsdtar"), ["-xf", source.path, "-C", folder.path, "--include", "*." + eitherCase])
            var unpacked = false
            do { try unpack.run(); unpack.waitUntilExit(); unpacked = unpack.terminationStatus == 0 } catch {}
            let found = Self.contents(of: folder).filter { $0.pathExtension.lowercased() == kind }
            guard unpacked, !found.isEmpty else {
                try? FileManager.default.removeItem(at: folder)
                throw ModProblem("Port couldn’t unpack “\(source.lastPathComponent)”. It may be damaged, locked with a password, or too big for the space left on this Mac.")
            }
            scratch = folder
            files = found
        } else {
            throw ModProblem("Port can’t add a .\(ending) file. Choose a .\(kind) file, or the .zip, .7z or .rar it came in.")
        }
    }

    func cleanUp() { if let scratch { try? FileManager.default.removeItem(at: scratch) } }

    /// The ordinary files in a folder, however deep. Links are left out: one could point anywhere on the Mac.
    private static func contents(of folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey]
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])?.allObjects as? [URL] ?? []
        return all.filter { (try? $0.resourceValues(forKeys: Set(keys)))?.isRegularFile == true && !$0.path.contains("/__MACOSX/") }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func nothing(_ kind: String, in source: URL, among names: [String]) -> ModProblem {
        let hasScript = names.contains { scripts.contains(($0 as NSString).pathExtension.lowercased()) }
        return ModProblem("There’s no .\(kind) file in “\(source.lastPathComponent)”." + (hasScript ? " It installs itself with a Windows program, which Port doesn’t run." : ""))
    }
}
