import Foundation

/// Where a game that takes loose files (`PlacedMods`) wants them, and which downloads Port can't make work there. A mod
/// that would be there but do nothing is refused, with the reason: most often that it needs a Windows program that
/// changes the game while it runs, which Port doesn't install.
enum ModLayout: Sendable {
    /// An Unreal game, which loads every package under its Paks folder. The path is the folder for mods in there.
    case paks(String)
    /// Oblivion Remastered: Unreal on the outside, with the old game and its plugins inside.
    case oblivion
    case cyberpunk
    case witcher
    case skyrim

    private static let unreal: Set<String> = ["pak", "ucas", "utoc"]
    private static let plugin: Set<String> = ["esp", "esm", "esl"]
    private static let oblivionData = "OblivionRemastered/Content/Dev/ObvData/Data"
    /// What the Creation Engine looks for in Skyrim's Data folder, besides plugins and their archives.
    private static let skyrimData: Set<String> = ["textures", "meshes", "scripts", "source", "sound", "music", "interface", "strings", "seq", "video", "grass", "lodsettings",
                                                  "materials", "shadersfx", "dialogueviews", "facegen", "calientetools"]

    /// The endings of the files that are taken from a download; empty for any that isn't a program.
    var kinds: Set<String> {
        switch self {
        case .paks: Self.unreal
        case .oblivion: Self.unreal.union(["esp", "esm"])
        case .cyberpunk: ["archive"]
        case .witcher, .skyrim: []
        }
    }

    /// Each file that belongs in the game, by its path within the game's folder.
    func place(_ package: ModPackage) throws -> [String: URL] {
        try refuseWhatNeedsMore(package)
        var placed = Placed(name: package.source.lastPathComponent)
        switch self {
        case .paks(let folder): try placePaks(package, in: folder, &placed)
        case .oblivion:
            try placePaks(package, in: "OblivionRemastered/Content/Paks/~mods", &placed)
            for file in package.files where Self.plugin.contains(file.pathExtension.lowercased()) { try placed.put(file, at: "\(Self.oblivionData)/\(file.lastPathComponent)") }
        case .cyberpunk:
            try refuseChoices(among: package.files, placed)
            for file in package.files { try placed.put(file, at: "archive/pc/mod/\(file.lastPathComponent)") }
        case .witcher:
            for file in package.files {
                let parts = package.path(of: file)
                // "modSomething/content/…", however deep in the download it is.
                guard let start = parts.indices.dropLast(2).first(where: { ["mod", "dlc"].contains(parts[$0].lowercased().prefix(3)) && parts[$0 + 1].lowercased() == "content" }) else { continue }
                let place = parts[start].lowercased().hasPrefix("mod") ? "Mods" : "DLC"
                try placed.put(file, at: ([place] + parts[start...]).joined(separator: "/"))
            }
        case .skyrim:
            var roots: Set<[String]> = []
            for file in package.files {
                let parts = package.path(of: file)
                let isLoose = Self.plugin.contains(file.pathExtension.lowercased()) || file.pathExtension.lowercased() == "bsa"
                guard let start = parts.dropLast().firstIndex(where: { Self.skyrimData.contains($0.lowercased()) }) ?? (isLoose ? parts.count - 1 : nil) else { continue }
                roots.insert(parts[..<start].map { $0.lowercased() })
                try placed.put(file, at: (["Data"] + parts[start...]).joined(separator: "/"))
            }
            if roots.count > 1 { throw placed.severalVersions }
        }
        guard !placed.files.isEmpty else { throw nothing(in: package) }
        return placed.files
    }

    private struct Placed {
        let name: String
        var files: [String: URL] = [:]
        private var taken: Set<String> = []

        init(name: String) { self.name = name }

        mutating func put(_ file: URL, at path: String) throws {
            guard taken.insert(path.lowercased()).inserted else { throw severalVersions }
            files[path] = file
        }

        var severalVersions: ModProblem {
            ModProblem("“\(name)” has several versions of the mod to choose from. Unpack it in Finder, then add the folder of the one you want.")
        }
    }

    private func placePaks(_ package: ModPackage, in folder: String, _ placed: inout Placed) throws {
        var files = package.files.filter { Self.unreal.contains($0.pathExtension.lowercased()) }
        // One chosen by itself may be a third of a package, with the rest beside it on disk.
        if files.first == package.source {
            files = Self.unreal.sorted().map { package.source.deletingPathExtension().appendingPathExtension($0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
        }
        let endings = Dictionary(grouping: files) { $0.deletingPathExtension().path.lowercased() }.mapValues { Set($0.map { $0.pathExtension.lowercased() }) }
        guard endings.values.allSatisfy({ $0 == ["pak"] || $0 == Self.unreal }) else {
            throw ModProblem("Part of “\(package.source.lastPathComponent)” is missing. A mod with a .ucas or .utoc file needs a .pak, a .ucas and a .utoc with the same name.")
        }
        try refuseChoices(among: files, placed)
        for file in files { try placed.put(file, at: "\(folder)/\(file.lastPathComponent)") }
    }

    /// Files that all end up in one folder but came in several are nearly always versions to choose between, such as
    /// "2x" and "5x", and the game would load them all.
    private func refuseChoices(among files: [URL], _ placed: Placed) throws {
        if Set(files.map { $0.deletingLastPathComponent().path }).count > 1 { throw placed.severalVersions }
    }

    // MARK: What Port can't make work

    private func refuseWhatNeedsMore(_ package: ModPackage) throws {
        let endings = Set(package.contents.compactMap { $0.last.map { ($0 as NSString).pathExtension.lowercased() } })
        let names = Set(package.contents.flatMap { $0.map { $0.lowercased() } })
        func refuse(_ needed: String) -> ModProblem { ModProblem("“\(package.source.lastPathComponent)” needs \(needed), which Port can’t install yet.") }
        let hasProgram = !endings.isDisjoint(with: ["dll", "asi"])
        switch self {
        case .paks, .oblivion:
            if names.contains("obse") { throw refuse("OBSE") }
            if hasProgram || endings.contains("lua") || names.contains("logicmods") { throw refuse("UE4SS, a mod loader") }
        case .cyberpunk:
            if endings.contains("lua") { throw refuse("Cyber Engine Tweaks") }
            if endings.contains("reds") { throw refuse("redscript") }
            if endings.contains("xl") { throw refuse("ArchiveXL") }
            if names.contains("tweaks") || endings.contains("tweak") { throw refuse("TweakXL") }
            if hasProgram { throw refuse("RED4ext or another mod loader") }
            if names.contains("info.json"), names.contains("archives") { throw refuse("REDmod") }
        case .witcher:
            if hasProgram { throw refuse("a mod loader") }
            if names.contains("user_config_matrix") { throw ModProblem("“\(package.source.lastPathComponent)” adds to the game’s settings menu, which Port can’t do yet.") }
        case .skyrim:
            if names.contains("moduleconfig.xml") { throw ModProblem("“\(package.source.lastPathComponent)” asks which parts of it to install, which Port can’t do yet. Unpack it in Finder, then add the folder of the part you want.") }
            if hasProgram || names.contains("skse") { throw refuse("SKSE or another mod loader") }
        }
    }

    private func nothing(in package: ModPackage) -> ModProblem {
        let wanted = switch self {
        case .witcher: "no mod for The Witcher 3 in “\(package.source.lastPathComponent)”. It should have a folder whose name starts with “mod”, with one called “content” inside."
        case .skyrim: "nothing in “\(package.source.lastPathComponent)” that Skyrim looks for, such as a plugin (.esp) or a folder called “textures” or “meshes”."
        default: "no mod in “\(package.source.lastPathComponent)”."
        }
        return ModProblem("There’s " + wanted)
    }

    /// What a file lays claim to, which two mods can't both have. Its place, and for a Witcher script also what it
    /// replaces in the game: with two of the same, the game stops with an error as it starts.
    func claims(_ path: String) -> [String] {
        let path = path.lowercased()
        guard case .witcher = self, path.hasPrefix("mods/"), path.hasSuffix(".ws"), let scripts = path.range(of: "/content/scripts/") else { return [path] }
        // The game's own scripts are in these folders. Under "local" are a mod's additions.
        let script = path[scripts.upperBound...]
        return script.hasPrefix("local/") ? [path] : [path, "script " + script]
    }

    // MARK: Plugins

    /// Where a Bethesda game's plugins go, within its folder.
    var pluginFolder: String { if case .oblivion = self { Self.oblivionData } else { "Data" } }
    var pluginListIsInGame: Bool { if case .oblivion = self { true } else { false } }

    /// The names of the plugins among a mod's files, which the game only loads once they are listed.
    func plugins(among paths: [String]) -> [String] {
        switch self {
        case .skyrim, .oblivion: paths.map { ($0 as NSString).lastPathComponent }.filter { Self.plugin.contains(($0 as NSString).pathExtension.lowercased()) }
        case .paks, .cyberpunk, .witcher: []
        }
    }

    func pluginList(_ folder: URL) -> PluginList? {
        switch self {
        case .skyrim: PluginList(Paths.drive.appendingPathComponent("users/port/AppData/Local/Skyrim Special Edition/Plugins.txt"), mark: "*")
        case .oblivion: PluginList(folder.appendingPathComponent(Self.oblivionData + "/Plugins.txt"), mark: "")
        case .paks, .cyberpunk, .witcher: nil
        }
    }
}

/// `Plugins.txt`, where a Bethesda game is told which plugins to load: a name on each line, in the order they load.
/// Lines Port didn't add stay as they are, to the byte.
struct PluginList {
    private let file: URL
    /// What goes before the name of a plugin that is on. Skyrim also lists the ones that are off, without it.
    private let mark: String
    private var lines: [String]
    private let original: [String]

    init(_ file: URL, mark: String) {
        self.file = file
        self.mark = mark
        // Latin 1 has a character for every byte, so what is read is written back the same.
        let text = (try? Data(contentsOf: file)).flatMap { String(data: $0, encoding: .isoLatin1) } ?? ""
        lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        original = lines
    }

    private func name(_ line: String) -> String { line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// The plugins that are on, in lower case.
    var names: Set<String> { Set(lines.map(name).filter { $0.hasPrefix(mark) }.map { String($0.dropFirst(mark.count)) }) }

    func adding(_ plugins: [String]) -> PluginList {
        let missing = plugins.filter { !names.contains($0.lowercased()) }
        guard !missing.isEmpty else { return self }
        var new = removing(missing)
        new.lines += missing.map { mark + $0 + "\r" }
        return new
    }

    func removing(_ plugins: [String]) -> PluginList {
        let unwanted = Set(plugins.flatMap { [$0.lowercased(), mark + $0.lowercased()] })
        var new = self
        new.lines.removeAll { unwanted.contains(name($0)) }
        return new
    }

    func save() throws {
        guard lines != original else { return }
        guard let data = lines.map({ $0 + "\n" }).joined().data(using: .isoLatin1) else { throw ModProblem("The game can’t load a plugin with letters like these in its name. Rename its .esp file first.") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }

    /// The plugins that one builds on, from the header it starts with: "TES4" and a size, then fields that each have a
    /// name of four letters, a size of two bytes and what they hold. None if it isn't laid out like that.
    static func masters(of plugin: URL) -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: plugin) else { return [] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 1 << 20), data.count > 24, data.prefix(4) == Data("TES4".utf8) else { return [] }
        let bytes = [UInt8](data)
        // Oblivion's header is four bytes shorter than Skyrim's.
        guard let start = [20, 24].first(where: { bytes.count >= $0 + 6 && bytes[$0..<$0 + 4].elementsEqual("HEDR".utf8) }) else { return [] }
        let end = min(bytes.count, start + (0..<4).reduce(0) { $0 | Int(bytes[4 + $1]) << (8 * $1) })
        var masters: [String] = [], at = start
        while at + 6 <= end {
            let size = Int(bytes[at + 4]) | Int(bytes[at + 5]) << 8
            guard at + 6 + size <= end else { break }
            if bytes[at..<at + 4].elementsEqual("MAST".utf8) { masters.append(String(decoding: bytes[at + 6..<at + 6 + size].prefix { $0 != 0 }, as: UTF8.self)) }
            at += 6 + size
        }
        return masters
    }
}
