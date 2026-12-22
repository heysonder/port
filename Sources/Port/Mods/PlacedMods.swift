import Foundation

/// The games whose mods are ordinary files put in the right folder. Port copies them there, and moves them out again to
/// turn a mod off. Which files, and which folder, is up to the game's `ModLayout`.
///
/// Port never puts a mod's file over one that is there already, whether it is the game's or another mod's. So taking a
/// mod out always gives back the game as it was, without a backup.
struct PlacedMods: ModRules {
    let game: Int
    let accepts: String
    let layout: ModLayout
    var kinds: Set<String> { layout.kinds }
    /// GameBanana's button for these games, where it has one, is for a mod manager of their own.
    let linkScheme: String? = nil

    static let all = [
        PlacedMods(game: 489830, accepts: "A .zip, .7z or .rar for Skyrim Special Edition. Mods that need SKSE won’t work yet.", layout: .skyrim),
        PlacedMods(game: 1091500, accepts: "An .archive file, or the .zip, .7z or .rar it came in. Mods that need Cyber Engine Tweaks, RED4ext or redscript won’t work yet.", layout: .cyberpunk),
        PlacedMods(game: 292030, accepts: "A .zip, .7z or .rar with a folder whose name starts with “mod”", layout: .witcher),
        PlacedMods(game: 990080, accepts: "A .pak file, or the .zip, .7z or .rar it came in", layout: .paks("Phoenix/Content/Paks/~mods")),
        PlacedMods(game: 1623730, accepts: "A .pak file, or the .zip, .7z or .rar it came in. Turn mods off before you join an official server.", layout: .paks("Pal/Content/Paks/~mods")),
        PlacedMods(game: 2623190, accepts: "A .pak or .esp file, or the .zip, .7z or .rar it came in. Mods that need OBSE or UE4SS won’t work yet.", layout: .oblivion),
        PlacedMods(game: 1332010, accepts: "A .pak file, or the .zip, .7z or .rar it came in", layout: .paks("Hk_project/Content/Paks/~mods")),
    ]

    // MARK: What is there

    /// What Port remembers of a mod: the only way to tell its files from the game's. Paths are within the game's folder.
    private struct Note: Codable { let name: String; let files: [String]; let size: Int64 }

    private static let recordName = "port-mods.json"
    /// Where a mod's files wait while it is off, in a folder for each mod. The game doesn't look here.
    private static let offName = "port-mods-off"

    private func record(_ folder: URL) -> URL { folder.appendingPathComponent(Self.recordName) }
    private func offFolder(_ id: String, _ folder: URL) -> URL { folder.appendingPathComponent(Self.offName).appendingPathComponent(id, isDirectory: true) }

    private func notes(_ folder: URL) throws -> [String: Note] {
        guard exists(record(folder)) else { return [:] }
        do { return try JSONDecoder().decode([String: Note].self, from: Data(contentsOf: record(folder))) } catch {
            throw ModProblem("Port couldn’t read its list of this game’s mods (\(Self.recordName) in the game’s folder), so it changed nothing.")
        }
    }

    private func write(_ notes: [String: Note], _ folder: URL) throws {
        if notes.isEmpty { return try remove([Self.recordName], in: folder) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(notes).write(to: record(folder), options: .atomic)
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Whether a mod's files are in the game. Not so while they wait in its off folder: a file with the same name in the
    /// game is then another mod's.
    private func isPlaced(_ id: String, _ note: Note, in folder: URL) -> Bool {
        !note.files.contains { exists(offFolder(id, folder).appendingPathComponent($0)) } && note.files.contains { exists(folder.appendingPathComponent($0)) }
    }

    func mods(in folder: URL) -> [Mod] {
        let listed = layout.pluginList(folder)?.names ?? []
        return ((try? notes(folder)) ?? [:]).compactMap { id, note -> Mod? in
            let placed = isPlaced(id, note, in: folder)
            guard placed || exists(offFolder(id, folder)) else { return nil }   // deleted in Finder, or with the game
            let isOn = placed && layout.plugins(among: note.files).allSatisfy { listed.contains($0.lowercased()) }
            return Mod(id: id, name: note.name, size: note.size, isOn: isOn)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Changing it

    func add(_ file: URL, named known: String?, to folder: URL) throws {
        let package = try ModPackage(file, kinds: kinds)
        defer { package.cleanUp() }
        let files = try layout.place(package)
        let name = known ?? title(package.name), paths = files.keys.sorted()
        // Forgets what was deleted in Finder, so that it doesn't count as being here.
        let present = Set(mods(in: folder).map(\.id))
        var notes = try self.notes(folder).filter { present.contains($0.key) }
        let size = files.values.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        if notes.values.contains(where: { $0.name == name && $0.size == size && $0.files == paths }) { throw ModProblem("“\(name)” is already here.") }
        try checkRoom(for: paths, named: name, notes, folder)
        for (path, file) in files where layout.plugins(among: [path]) != [] { try checkMasters(of: file, among: paths, folder) }

        let id = (1...).lazy.map { "mod\($0)" }.first { notes[$0] == nil && !exists(offFolder($0, folder)) }!
        do {
            for path in paths {
                let to = folder.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: files[path]!, to: to)
            }
            notes[id] = Note(name: name, files: paths, size: size)
            try write(notes, folder)
            try layout.pluginList(folder)?.adding(layout.plugins(among: paths)).save()
        } catch {
            // Every path was free a moment ago, so what is there now was put there above.
            try? remove(paths, in: folder)
            notes[id] = nil
            try? write(notes, folder)
            throw error
        }
    }

    func turn(_ mod: Mod, on: Bool, in folder: URL) throws {
        let notes = try self.notes(folder)
        guard let note = notes[mod.id] else { return }
        let off = offFolder(mod.id, folder), plugins = layout.plugins(among: note.files)
        if on {
            if !isPlaced(mod.id, note, in: folder) {
                try checkRoom(for: note.files, named: note.name, notes.filter { $0.key != mod.id }, folder)
                for path in note.files where layout.plugins(among: [path]) != [] { try checkMasters(of: off.appendingPathComponent(path), among: note.files, folder) }
                try move(note.files, from: off, to: folder)
            }
            try layout.pluginList(folder)?.adding(plugins).save()
        } else {
            try layout.pluginList(folder)?.removing(plugins).save()
            try move(note.files, from: folder, to: off)
        }
    }

    func remove(_ mod: Mod, from folder: URL) throws {
        var notes = try self.notes(folder)
        guard let note = notes[mod.id] else { return }
        if isPlaced(mod.id, note, in: folder) {
            try layout.pluginList(folder)?.removing(layout.plugins(among: note.files)).save()
            try remove(note.files, in: folder)
        }
        try remove(note.files.map { "\(Self.offName)/\(mod.id)/\($0)" }, in: folder)
        notes[mod.id] = nil
        try write(notes, folder)
    }

    func rename(_ mod: Mod, to name: String, in folder: URL) throws {
        var notes = try self.notes(folder)
        guard let note = notes[mod.id] else { return }
        notes[mod.id] = Note(name: name, files: note.files, size: note.size)
        try write(notes, folder)
    }

    /// Only a list of plugins inside the game's folder is undone by an update; one kept with the settings is the game's
    /// to change, and the person's, who can turn plugins off in the game.
    func mend(_ folder: URL) throws {
        guard layout.pluginListIsInGame, exists(record(folder)) else { return }
        let plugins = try notes(folder).filter { isPlaced($0.key, $0.value, in: folder) }.flatMap { layout.plugins(among: $0.value.files) }
        guard let list = layout.pluginList(folder), !plugins.allSatisfy({ list.names.contains($0.lowercased()) }) else { return }
        try list.adding(plugins.sorted()).save()
    }

    // MARK: Files

    /// Refuses files that would land on others, or that the game would mix up with another mod's.
    private func checkRoom(for paths: [String], named name: String, _ notes: [String: Note], _ folder: URL) throws {
        let wanted = Set(paths.flatMap(layout.claims))
        for (id, note) in notes where isPlaced(id, note, in: folder) && !wanted.isDisjoint(with: note.files.flatMap(layout.claims)) {
            throw ModProblem("“\(name)” and “\(note.name)” change the same thing, so only one of them can be on. Turn off “\(note.name)” first, or remove it if this is a newer version.")
        }
        if let taken = paths.first(where: { exists(folder.appendingPathComponent($0)) }) {
            throw ModProblem("“\(name)” would replace “\(taken)”, which is already in the game’s folder and wasn’t put there by Port. Port left it alone.")
        }
    }

    /// A Bethesda game closes as it starts when a plugin builds on one that isn't there.
    private func checkMasters(of plugin: URL, among paths: [String], _ folder: URL) throws {
        let own = Set(layout.plugins(among: paths).map { $0.lowercased() })
        let missing = PluginList.masters(of: plugin).filter { !own.contains($0.lowercased()) && !exists(folder.appendingPathComponent(layout.pluginFolder).appendingPathComponent($0)) }
        if !missing.isEmpty { throw ModProblem("“\(plugin.lastPathComponent)” needs \(missing.map { "“\($0)”" }.joined(separator: " and ")), which isn’t in the game. Add the mod that comes from first.") }
    }

    /// Moves all of them or, if one can't be, none. One that has been deleted in the meantime is passed over.
    private func move(_ paths: [String], from: URL, to: URL) throws {
        var moved: [String] = []
        do {
            for path in paths where exists(from.appendingPathComponent(path)) {
                let new = to.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: from.appendingPathComponent(path), to: new)
                moved.append(path)
            }
        } catch {
            for path in moved { try? FileManager.default.moveItem(at: to.appendingPathComponent(path), to: from.appendingPathComponent(path)) }
            throw error
        }
        prune(paths, in: from)
        if from.deletingLastPathComponent().lastPathComponent == Self.offName { prune([from.lastPathComponent + "/-"], in: from.deletingLastPathComponent()); rmdir(from.deletingLastPathComponent().path) }
    }

    private func remove(_ paths: [String], in folder: URL) throws {
        for path in paths where exists(folder.appendingPathComponent(path)) { try FileManager.default.removeItem(at: folder.appendingPathComponent(path)) }
        prune(paths, in: folder)
    }

    /// Takes out the folders these files were in, where nothing is left in them.
    private func prune(_ paths: [String], in folder: URL) {
        let folders = Set(paths.flatMap { path in
            let parts = path.split(separator: "/").dropLast()
            return parts.indices.map { parts[...$0].joined(separator: "/") }
        })
        for path in folders.sorted(by: { $0.count > $1.count }) { rmdir(folder.appendingPathComponent(path).path) }   // refuses one that isn't empty
    }

    /// Nexus Mods, where most of these come from, ends a download's name with numbers: "Better Roads-1234-1-2-1700000000".
    private func title(_ name: String) -> String {
        let own = name.replacingOccurrences(of: #"-\d+(-[0-9A-Za-z.]+)*-\d{9,}( ?\(\d+\))?$"#, with: "", options: .regularExpression)
        return own.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
    }
}
