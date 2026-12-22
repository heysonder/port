import Foundation

/// Deadlock reads mods from `game/citadel/addons`, as Source 2 packages named `pak01_dir.vpk` to `pak99_dir.vpk`; where
/// two change the same thing, the lower number wins. It only looks there once `gameinfo.gi` lists the folder, and an
/// update of the game can put that file back to how Valve ships it.
struct DeadlockMods: ModRules {
    let game = 1422450
    let accepts = "A .vpk file, or the .zip, .7z or .rar it came in"
    let kinds: Set<String> = ["vpk"]
    let linkScheme: String? = "deadlock-mod-manager"

    private static let offEnding = ".off"
    private static let recordName = "port-mods.json"
    private static let mapsID = "maps"

    private func citadel(_ folder: URL) -> URL { folder.appendingPathComponent("game/citadel", isDirectory: true) }
    private func addons(_ folder: URL) -> URL { citadel(folder).appendingPathComponent("addons", isDirectory: true) }

    // MARK: What is there

    /// What Port remembers of a mod it added, since the file's name has to be a number. The size tells it apart from
    /// another file that has taken the number since.
    private struct Note: Codable { let name: String; let size: Int64 }

    private func notes(_ folder: URL) -> [String: Note] {
        (try? Data(contentsOf: addons(folder).appendingPathComponent(Self.recordName))).flatMap { try? JSONDecoder().decode([String: Note].self, from: $0) } ?? [:]
    }

    private func write(_ notes: [String: Note], _ folder: URL) throws {
        let record = addons(folder).appendingPathComponent(Self.recordName)
        if notes.isEmpty { return try FileManager.default.removeItem(at: record) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(notes).write(to: record, options: .atomic)
    }

    private func names(in url: URL) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [] }
    private func size(_ url: URL) -> Int64 { Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }

    /// "pak07" for any file that uses that number, whether it is on, off or one part of several.
    private func number(_ file: String) -> String? {
        let name = file.lowercased()
        guard name.range(of: #"^pak\d\d_(dir|\d+)\.vpk(\.off)?$"#, options: .regularExpression) != nil else { return nil }
        return String(name.prefix(5))
    }

    private func files(of id: String, in folder: URL) -> [URL] {
        if id == Self.mapsID {
            let place = addons(folder).appendingPathComponent("maps")
            return names(in: place).filter { $0.lowercased().hasSuffix(".vpk") || $0.lowercased().hasSuffix(".vpk" + Self.offEnding) }.sorted().map { place.appendingPathComponent($0) }
        }
        return names(in: addons(folder)).filter { number($0) == id }.map { addons(folder).appendingPathComponent($0) }
    }

    func mods(in folder: URL) -> [Mod] {
        let notes = self.notes(folder), all = names(in: addons(folder))
        let numbered = Set(all.compactMap(number)).sorted().compactMap { id -> Mod? in
            guard let main = all.first(where: { number($0) == id && $0.lowercased().hasPrefix(id + "_dir") }) else { return nil }
            let note = notes[id].flatMap { $0.size == size(addons(folder).appendingPathComponent(main)) ? $0 : nil }
            return Mod(id: id, name: note?.name ?? main.replacingOccurrences(of: Self.offEnding, with: ""),
                       size: files(of: id, in: folder).reduce(0) { $0 + size($1) }, isOn: !main.lowercased().hasSuffix(Self.offEnding))
        }
        return numbered + (maps(folder).map { [$0] } ?? [])
    }

    /// Whole maps, which somebody put in by hand, as one mod: Project Sol is two of them, and they belong together. A map
    /// has to match the version of the game it is played with, so after an update that made the game stop looking for
    /// mods they are off, until they are turned on again.
    private func maps(_ folder: URL) -> Mod? {
        let files = self.files(of: Self.mapsID, in: folder)
        guard !files.isEmpty else { return nil }
        let isSol = FileManager.default.fileExists(atPath: citadel(folder).appendingPathComponent("gameinfo.gi.project_sol_backup").path)   // its installer leaves this
        let names = files.map { $0.lastPathComponent.replacingOccurrences(of: Self.offEnding, with: "").replacingOccurrences(of: ".vpk", with: "") }
        let isListed = (try? GameInfo(citadel(folder)))?.listsAddons ?? false
        return Mod(id: Self.mapsID, name: isSol ? "Project Sol" : names.joined(separator: ", "), size: files.reduce(0) { $0 + size($1) },
                   isOn: isListed && files.contains { !$0.lastPathComponent.lowercased().hasSuffix(Self.offEnding) },
                   detail: files.count == 1 ? "Replaces a map" : "Replaces \(files.count) maps", canAddAgain: false, canRename: false)
    }

    /// Makes the game look for mods. If it had stopped, maps left from before the update stay off.
    private func startLooking(_ folder: URL) throws {
        guard let info = try GameInfo(citadel(folder)).listingAddons() else { return }
        for map in files(of: Self.mapsID, in: folder) { try rename(map, on: false) }
        try info.save()
    }

    private func rename(_ file: URL, on: Bool) throws {
        let name = file.lastPathComponent, isOn = !name.lowercased().hasSuffix(Self.offEnding)
        guard isOn != on else { return }
        let new = on ? String(name.dropLast(Self.offEnding.count)) : name + Self.offEnding
        try FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent(new))
    }

    // MARK: Changing it

    func add(_ file: URL, named name: String?, to folder: URL) throws {
        let package = try ModPackage(file, kinds: kinds)
        defer { package.cleanUp() }
        // A package can come in parts: skin_dir.vpk lists what is in skin_000.vpk, skin_001.vpk and so on.
        let parts = package.files.filter { partNumber($0) != nil }
        let mains = package.files.filter { partNumber($0) == nil }
        guard !mains.isEmpty else { throw ModProblem("“\(file.lastPathComponent)” is one part of a mod. Add the file ending in _dir.vpk, with the others beside it.") }
        for main in mains {
            guard isPackage(main) else { throw ModProblem("“\(main.lastPathComponent)” isn’t a mod Deadlock can read. It may be damaged, or not fully downloaded.") }
            if FileManager.default.fileExists(atPath: citadel(folder).appendingPathComponent("maps/" + main.lastPathComponent).path) {
                throw ModProblem("“\(main.lastPathComponent)” replaces a whole map, which Port can’t install yet.")
            }
        }
        // Looked at before anything is copied, so that a file Port can't work with leaves the game as it was.
        _ = try GameInfo(citadel(folder)).listingAddons()
        try FileManager.default.createDirectory(at: addons(folder), withIntermediateDirectories: true)
        let existing = names(in: addons(folder))
        let taken = Set(existing.compactMap(number))
        let free = (1...99).map { String(format: "pak%02d", $0) }.filter { !taken.contains($0) }
        guard free.count >= mains.count else { throw ModProblem("Deadlock can hold 99 mods, and there’s no room for this one. Remove some first.") }

        var copied: [URL] = []
        do {
            var notes = self.notes(folder).filter { taken.contains($0.key) }   // and forgets what was deleted in Finder
            for (id, main) in zip(free, mains) {
                let title = self.title(main, in: package, named: name, isAlone: mains.count == 1)
                if notes.values.contains(where: { $0.name == title && $0.size == size(main) }) { throw ModProblem("“\(title)” is already here.") }
                let copy = { (from: URL, ending: String) in
                    let to = addons(folder).appendingPathComponent("\(id)_\(ending).vpk")
                    copied.append(to)
                    try FileManager.default.copyItem(at: from, to: to)
                }
                let besides = siblings(of: main, among: parts)
                for part in besides { try copy(part, partNumber(part)!) }
                try copy(main, "dir")
                notes[id] = Note(name: title, size: size(main))
            }
            try write(notes, folder)
            try startLooking(folder)
        } catch {
            copied.forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
    }

    func turn(_ mod: Mod, on: Bool, in folder: URL) throws {
        // Before the mod is on, so that it never says it is on in a game that doesn't look for it.
        if on { try startLooking(folder) }
        // One in parts is off when the file that lists them is.
        for file in files(of: mod.id, in: folder) where mod.id == Self.mapsID || file.lastPathComponent.lowercased().hasPrefix(mod.id + "_dir") {
            try rename(file, on: on)
        }
        if !on { try stopLookingIfEmpty(folder) }
    }

    func remove(_ mod: Mod, from folder: URL) throws {
        for file in files(of: mod.id, in: folder) { try FileManager.default.removeItem(at: file) }
        var notes = self.notes(folder)
        if notes.removeValue(forKey: mod.id) != nil { try write(notes, folder) }
        try stopLookingIfEmpty(folder)
    }

    /// A mod put there by hand gets a note this way too, and counts as one Port added from then on.
    func rename(_ mod: Mod, to name: String, in folder: URL) throws {
        guard mod.canRename, let main = files(of: mod.id, in: folder).first(where: { $0.lastPathComponent.lowercased().hasPrefix(mod.id + "_dir") }) else { return }
        var notes = self.notes(folder)
        notes[mod.id] = Note(name: name, size: size(main))
        try write(notes, folder)
    }

    func mend(_ folder: URL) throws {
        let notes = self.notes(folder)
        guard !notes.isEmpty, mods(in: folder).contains(where: { $0.isOn && notes[$0.id] != nil }) else { return }
        try startLooking(folder)
    }

    /// With no mod left on, `gameinfo.gi` goes back to how Valve wrote it, unless somebody else changed it.
    private func stopLookingIfEmpty(_ folder: URL) throws {
        guard !mods(in: folder).contains(where: \.isOn) else { return }
        try GameInfo(citadel(folder)).withoutAddons()?.save()
    }

    // MARK: Packages

    /// "000" for skin_000.vpk.
    private func partNumber(_ file: URL) -> String? {
        let name = file.deletingPathExtension().lastPathComponent
        return name.range(of: #"_\d{3}$"#, options: .regularExpression).map { String(name[$0].dropFirst()) }
    }

    private func siblings(of main: URL, among parts: [URL]) -> [URL] {
        let name = main.deletingPathExtension().lastPathComponent.lowercased()
        guard name.hasSuffix("_dir") else { return [] }
        // Chosen by itself, it still needs the parts that are beside it on disk.
        let folder = main.deletingLastPathComponent()
        let candidates = parts.isEmpty ? names(in: folder).filter { $0.lowercased().hasSuffix(".vpk") }.map { folder.appendingPathComponent($0) } : parts
        return candidates.filter { part in
            guard let number = partNumber(part), part.deletingLastPathComponent().path == folder.path else { return false }
            return part.deletingPathExtension().lastPathComponent.lowercased() == name.dropLast(3) + number
        }
    }

    /// Every Source package starts with the same four bytes.
    private func isPackage(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 4)) == Data([0x34, 0x12, 0xAA, 0x55])
    }

    /// The file's own name, unless that is only a number; then the download's, with the folder it was in when there are several.
    private func title(_ main: URL, in package: ModPackage, named name: String?, isAlone: Bool) -> String {
        if let name { return isAlone ? name : "\(name): \(title(main, in: package, named: nil, isAlone: false))" }
        var own = main.deletingPathExtension().lastPathComponent
        if own.lowercased().hasSuffix("_dir") { own = String(own.dropLast(4)) }
        if own.range(of: #"^pak\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            let within = main.deletingLastPathComponent().lastPathComponent
            own = isAlone || within.hasPrefix("mod-") || within == package.name ? package.name + (isAlone ? "" : " \(own)") : within
        }
        return own.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
    }
}
