import Foundation

/// Games' own settings and progress kept in the Windows registry, carried from Iridium 26's cellar to Iridium 27's
/// (`Cellar.moveFromIridium26`). Unity games keep everything there, under the current user's Software key, named
/// for the studio and the game. Wine stores the registry as text in its own format; this turns the sections worth
/// moving into a .reg file for regedit.
///
/// The file is a Unicode one ("Windows Registry Editor Version 5.00"). regedit reads a REGEDIT4 file through the
/// Windows code page, which changes any text it can't show, and a value has to come over exactly as it was.
/// Strings regedit can't write as text (control characters, or halves of a pair Swift can't hold alone) and
/// every expandable or multi-part string go over as their raw UTF-16 bytes, which regedit stores untouched.
enum RegistryMove {
    /// Keys under Software that belong to Windows, Wine, Steam or Port itself (Port's own settings all live under
    /// Microsoft, Valve and Wine), not to a game. Each engine keeps its own. Rockstar's launcher isn't moved, so its
    /// record would point at an install that isn't there.
    static let skipped: Set<String> = ["microsoft", "wine", "valve", "classes", "chromium", "google", "policies", "codeweavers", "rockstar games"]

    /// One key from a Wine registry file: its path, as Windows names it, and its values in .reg form.
    struct Section {
        var path: String
        var values: [String]
        var isLink = false
    }

    /// Every key in a Wine registry file, in lower case, to tell what Iridium 27 has already.
    static func keys(in wineFile: String) -> Set<String> {
        Set(sections(in: wineFile).map { $0.path.lowercased() })
    }

    /// The .reg text for the games' keys in Iridium 26's user.reg that Iridium 27's doesn't have yet, one block per key.
    static func gameSections(from wineFile: String, except present: Set<String>) -> [String] {
        sections(in: wineFile).filter { section in
            guard !section.isLink, !present.contains(section.path.lowercased()) else { return false }
            var parts = section.path.split(separator: "\\").map { $0.lowercased() }
            guard parts.count >= 2, parts[0] == "software" else { return false }
            if parts[1] == "wow6432node" { parts.removeFirst() }
            return parts.count >= 2 && !skipped.contains(parts[1])
        }.map { section in
            (["[HKEY_CURRENT_USER\\\(section.path)]"] + section.values).joined(separator: "\r\n")
        }
    }

    /// Reads Wine's format: "[Key\\Path] 1700000000" heads each key, "#" lines are Wine's notes (time, class),
    /// and long binary values carry on over lines ending in a backslash.
    static func sections(in wineFile: String) -> [Section] {
        var result: [Section] = []
        var lines = wineFile.split(separator: "\n", omittingEmptySubsequences: false).map { String($0.hasSuffix("\r") ? $0.dropLast() : $0) }[...]
        while let first = lines.popFirst() {
            var line = first
            while line.hasSuffix("\\"), let next = lines.first, next.hasPrefix(" ") {
                line = String(line.dropLast()) + next.trimmingCharacters(in: .whitespaces)
                lines.removeFirst()
            }
            if line.hasPrefix("[") {
                var scalars = line.unicodeScalars.dropFirst()[...]
                guard let path = unescape(&scalars, until: "]"), let text = string(path), !text.isEmpty,
                      text.unicodeScalars.allSatisfy({ $0.value >= 32 }) else {
                    result.append(Section(path: "", values: [], isLink: true))   // a name regedit can't write is left behind
                    continue
                }
                result.append(Section(path: text, values: []))
            } else if !result.isEmpty, line.hasPrefix("#link") {
                result[result.count - 1].isLink = true
            } else if !result.isEmpty, line.hasPrefix("\"") || line.hasPrefix("@=") {
                if let value = convert(line) { result[result.count - 1].values.append(value) }
            }
        }
        return result.filter { !$0.path.isEmpty }
    }

    /// One value line, from Wine's form to regedit's.
    static func convert(_ line: String) -> String? {
        var scalars = line.unicodeScalars[...]
        let name: String
        if scalars.first == "@" {
            name = "@"
            scalars = scalars.dropFirst()
        } else {
            scalars = scalars.dropFirst()
            guard let units = unescape(&scalars, until: "\""), let text = string(units), let written = quoted(text) else { return nil }
            name = written
        }
        guard scalars.first == "=" else { return nil }
        let data = String(String.UnicodeScalarView(scalars.dropFirst()))
        if data.hasPrefix("dword:") || data.hasPrefix("hex:") || data.hasPrefix("hex(") { return "\(name)=\(data)" }
        // Strings: plain ones in quotes, typed ones (2: expandable, 7: multi-part) after "str(n):".
        var type = 1, rest = Substring(data)
        if data.hasPrefix("str("), let close = data.firstIndex(of: ")"), let parsed = Int(data[data.index(data.startIndex, offsetBy: 4)..<close], radix: 16) {
            type = parsed
            rest = data[data.index(after: close)...]
            guard rest.hasPrefix(":") else { return nil }
            rest = rest.dropFirst()
        }
        guard rest.hasPrefix("\"") else { return nil }
        var body = rest.unicodeScalars.dropFirst()[...]
        guard let units = unescape(&body, until: "\"") else { return nil }
        if type == 1, let text = string(units), let written = quoted(text) { return "\(name)=\(written)" }
        let bytes = (units + [0]).flatMap { [UInt8($0 & 0xff), UInt8($0 >> 8)] }
        return "\(name)=hex(\(String(type, radix: 16))):" + bytes.map { String(format: "%02x", $0) }.joined(separator: ",")
    }

    /// Text in quotes as regedit reads it: only backslash, quote, and line breaks are escaped; nothing else can be.
    private static func quoted(_ text: String) -> String? {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            default:
                guard scalar.value >= 32 else { return nil }
                out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    /// UTF-16 to text, only when nothing would be lost on the way: a lone half of a pair would be.
    private static func string(_ units: [UInt16]) -> String? {
        let text = String(decoding: units, as: UTF16.self)
        return Array(text.utf16) == units ? text : nil
    }

    /// Wine's escapes, as its server reads them (`parse_strW`): C escapes, \x with up to four hex digits, octal
    /// with up to three, and a backslash before anything else stands for that character. Stops after `end`.
    private static func unescape(_ scalars: inout Substring.UnicodeScalarView.SubSequence, until end: Unicode.Scalar) -> [UInt16]? {
        var out: [UInt16] = []
        func hex(_ s: Unicode.Scalar?) -> UInt16? { s.flatMap { UInt16(String($0), radix: 16) } }
        func octal(_ s: Unicode.Scalar?) -> UInt16? { s.flatMap { $0.value >= 48 && $0.value <= 55 ? UInt16($0.value - 48) : nil } }
        let escapes: [Unicode.Scalar: UInt16] = ["a": 7, "b": 8, "e": 27, "f": 12, "n": 10, "r": 13, "t": 9, "v": 11]
        while let scalar = scalars.popFirst() {
            if scalar == end { return out }
            guard scalar == "\\" else { out.append(contentsOf: Array(String(scalar).utf16)); continue }
            guard let next = scalars.popFirst() else { return nil }
            if let code = escapes[next] { out.append(code) }
            else if next == "x" {
                guard var value = hex(scalars.first) else { out.append(UInt16(UInt8(ascii: "x"))); continue }
                scalars.removeFirst()
                for _ in 0..<3 { guard let digit = hex(scalars.first) else { break }; value = value &* 16 &+ digit; scalars.removeFirst() }
                out.append(value)
            } else if var value = octal(next) {
                for _ in 0..<2 { guard let digit = octal(scalars.first) else { break }; value = value * 8 + digit; scalars.removeFirst() }
                out.append(value)
            } else { out.append(contentsOf: Array(String(next).utf16)) }
        }
        return nil
    }
}
