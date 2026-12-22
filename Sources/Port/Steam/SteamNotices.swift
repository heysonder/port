import Foundation

/// Steam's own "Download Complete", turned off while Port shows one of its own (`DownloadNotice`).
///
/// Steam has no setting for only this one. Its two switches hide or silence nearly every pop-up, friends' messages and
/// cloud trouble included, and look to follow the account to other computers. So the one entry for it is changed in
/// the script Steam draws its interface with, in this cellar only: its pop-up is off, and its sound has a name that
/// no sound has. The file keeps its size and its date. Where the entry doesn't read exactly as expected, as in some
/// later Steam, nothing is changed and Steam shows its own beside Port's. A Steam that updates itself puts its script
/// back, and Port changes it again before the next start. Changing it back needs nothing but the file.
enum SteamNotices {
    private static let name = Data(#"strTest:"Download Complete""#.utf8)
    private static let loud = /showToast:!0,sound:([\w$]+)\.ToastMisc,eFeature:\d+,$/
    private static let quiet = /showToast:!1,sound:([\w$]+)\.ToastMisX,eFeature:\d+,$/

    /// Only while Steam isn't running, which reads the script as it starts.
    static func setDownloadComplete(quiet isQuiet: Bool, in folder: URL = Paths.steam.appendingPathComponent("steamui")) {
        let files = FileManager.default
        for file in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where file.lastPathComponent.hasPrefix("chunk~") && file.pathExtension == "js" {
            guard var script = try? Data(contentsOf: file, options: .mappedIfSafe), let found = script.range(of: name),
                  script.range(of: name, in: found.upperBound..<script.endIndex) == nil else { continue }
            let before = max(script.startIndex, found.lowerBound - 120)..<found.lowerBound
            guard let text = String(data: script[before], encoding: .ascii), text.firstMatch(of: isQuiet ? loud : quiet) != nil else { continue }
            let changed = isQuiet ? swap(text, "showToast:!0", "showToast:!1", ".ToastMisc", ".ToastMisX")
                                  : swap(text, "showToast:!1", "showToast:!0", ".ToastMisX", ".ToastMisc")
            guard changed.utf8.count == before.count, let old = try? files.attributesOfItem(atPath: file.path) else { continue }
            script.replaceSubrange(before, with: Data(changed.utf8))
            do {
                try script.write(to: file, options: .atomic)
                try files.setAttributes([.modificationDate: old[.modificationDate] ?? Date(), .posixPermissions: old[.posixPermissions] ?? 0o644], ofItemAtPath: file.path)
            } catch { Steam.note("port: Steam's own download notification couldn't be changed: \(error.localizedDescription)") }
        }
    }

    /// The last of each, which is the entry's own: the text before it can hold the end of another entry.
    private static func swap(_ text: String, _ toast: String, _ newToast: String, _ sound: String, _ newSound: String) -> String {
        var text = text
        for (old, new) in [(toast, newToast), (sound, newSound)] {
            if let place = text.range(of: old, options: .backwards) { text.replaceSubrange(place, with: new) }
        }
        return text
    }
}
