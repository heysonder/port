import SwiftUI

/// A Steam post's text, which is written in BBCode ("[b]bold[/b]"), as pieces that can be drawn one after another.
enum PostText {
    enum Piece: Equatable {
        case heading(AttributedString, level: Int)
        case text(AttributedString)
        /// A line in a list. Without a mark it carries on the one above.
        case item(AttributedString, mark: String?, depth: Int)
        case image(URL)
        case video(URL, picture: URL?)
        case rule
    }

    private struct List { let isNumbered: Bool; var count = 0 }

    private static let known: Set<String> = ["p", "b", "i", "u", "strike", "h1", "h2", "h3", "h4", "h5", "list", "olist", "*", "img", "url",
        "dynamiclink", "previewyoutube", "video", "hr", "table", "tr", "td", "th", "quote", "spoiler", "code", "c", "noparse", "carousel", "expand"]

    static func pieces(of source: String) -> [Piece] {
        var pieces: [Piece] = [], line = AttributedString(), on: Set<String> = [], link: URL?
        var lists: [List] = [], mark: String?, heading = 0, address: String?   // the text of an [img] or a bare [url]

        func flush() {
            let isBlank = String(line.characters).allSatisfy(\.isWhitespace)
            defer { line = AttributedString() }
            guard !isBlank else { return }
            if heading > 0 { pieces.append(.heading(line, level: heading)) }
            else if !lists.isEmpty { pieces.append(.item(line, mark: mark, depth: lists.count)); mark = nil }
            else { pieces.append(.text(line)) }
        }
        func write(_ text: Substring) {
            for (index, part) in text.replacingOccurrences(of: "\\[", with: "[").split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                if index > 0 { flush() }
                var run = AttributedString(String(part))
                var intent: InlinePresentationIntent = []
                if on.contains("b") || on.contains("th") { intent.insert(.stronglyEmphasized) }
                if on.contains("i") { intent.insert(.emphasized) }
                if on.contains("strike") { intent.insert(.strikethrough) }
                if on.contains("code") || on.contains("c") { intent.insert(.code) }
                if !intent.isEmpty { run.inlinePresentationIntent = intent }
                if let link { run.link = link }
                if on.contains("u") || link != nil { run.underlineStyle = .single }
                line += run
            }
        }

        let tag = /\[(\/?)([A-Za-z0-9]+|\*)((?:[= ][^\]]*)?)\]/
        var rest = source[...]
        while let match = rest.firstMatch(of: tag) {
            let before = rest[..<match.range.lowerBound], name = match.2.lowercased(), closes = !match.1.isEmpty
            rest = rest[match.range.upperBound...]
            if before.hasSuffix("\\") || !known.contains(name) {   // written to be read, not a tag
                write(before.hasSuffix("\\") ? before.dropLast() : before)
                write(source[match.range])
                continue
            }
            if address != nil { address! += before } else { write(before) }
            let value = String(match.3)
            switch name {
            case "p", "tr", "quote", "table", "carousel", "expand": flush()
            case "h1", "h2", "h3", "h4", "h5":
                flush()
                heading = closes ? 0 : Int(name.suffix(1)) ?? 1
            case "list", "olist":
                flush()
                if !closes { lists.append(List(isNumbered: name == "olist")) } else { _ = lists.popLast() }
                mark = nil
            case "*":
                flush()
                guard !closes, !lists.isEmpty else { break }
                lists[lists.count - 1].count += 1
                mark = lists.last!.isNumbered ? "\(lists.last!.count)." : "•"
            case "td", "th":
                if closes { on.remove(name); write("   ") } else { on.insert(name) }
            case "img":
                if let source = attribute("src", in: value) {
                    if !closes, let url = web(source) { flush(); pieces.append(.image(url)) }
                } else if closes {
                    if let url = address.flatMap(web) { flush(); pieces.append(.image(url)) }
                    address = nil
                } else { address = "" }
            case "url":
                link = closes ? nil : web(attribute("", in: value) ?? String(rest.prefix { $0 != "[" }))
            case "dynamiclink":
                if !closes, let url = attribute("href", in: value).flatMap(web) { flush(); link = url; write("Open on Steam"); link = nil; flush() }
            case "previewyoutube":
                let id = attribute("", in: value)?.prefix { $0 != ";" } ?? ""
                if !closes, id.wholeMatch(of: /[A-Za-z0-9_-]{6,20}/) != nil, let url = URL(string: "https://www.youtube.com/watch?v=\(id)") {
                    flush()
                    pieces.append(.video(url, picture: URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")))
                }
            case "video":
                if !closes, let url = (attribute("mp4", in: value) ?? attribute("webm", in: value)).flatMap(web) {
                    flush()
                    pieces.append(.video(url, picture: attribute("poster", in: value).flatMap(web)))
                }
            case "hr":
                if !closes { flush(); pieces.append(.rule) }
            default:
                if closes { on.remove(name) } else { on.insert(name) }
            }
        }
        write(rest)
        flush()
        return outlined(pieces)
    }

    /// Patch notes written as plain lines. "- " or "• " starts a line of a list. "[ MAPS ]" names a section, and so does
    /// a short line just above a list ("Street Brawl Hotfix:", "Mirage:"): a section of its own when none has begun,
    /// otherwise a heading inside the one it is in.
    private static func outlined(_ source: [Piece]) -> [Piece] {
        let pieces: [Piece] = source.map { piece in
            guard case .text(var text) = piece else { return piece }
            let line = String(text.characters)
            let lead = line.prefix { $0 == " " }.count
            let rest = line.dropFirst(lead)
            guard let mark = rest.first, "-•*–".contains(mark), rest.dropFirst().first == " " else { return piece }
            var index = text.characters.startIndex
            text.characters.formIndex(&index, offsetBy: lead + 2)
            text.removeSubrange(text.startIndex..<index)
            return .item(text, mark: "•", depth: 1)
        }
        var hasSection = false
        return pieces.indices.map { index in
            if case .heading(_, let level) = pieces[index], level <= 2 { hasSection = true }
            guard case .text(let text) = pieces[index] else { return pieces[index] }
            let line = String(text.characters).trimmingCharacters(in: .whitespaces)
            if let section = line.wholeMatch(of: /\[\s*([^\[\]]{1,60}?)\s*\]/)?.1 {
                hasSection = true
                let words = section.uppercased() == section ? section.capitalized : String(section)
                return .heading(AttributedString(words), level: 2)
            }
            let nextIsList = index + 1 < pieces.count && { if case .item = pieces[index + 1] { true } else { false } }()
            if nextIsList, line.count <= 48, !line.hasSuffix("."), !line.hasSuffix("!"), !line.hasSuffix("?") {
                let name = line.hasSuffix(":") ? String(line.dropLast()) : line
                defer { hasSection = true }
                return .heading(AttributedString(name), level: hasSection ? 3 : 2)
            }
            return pieces[index]
        }
    }

    /// `name="value"`, or with no name the value right after the tag: `[url=value]`.
    private static func attribute(_ name: String, in text: String) -> String? {
        guard let start = text.range(of: name.isEmpty ? "=" : " \(name)=", options: name.isEmpty ? .anchored : []) else { return nil }
        let value = text[start.upperBound...]
        return value.first == "\"" ? String(value.dropFirst().prefix { $0 != "\"" }) : String(value.prefix { $0 != " " })
    }

    /// Only web addresses: a post has no business opening anything else on the Mac.
    private static func web(_ text: String) -> URL? {
        let images = "https://clan.akamai.steamstatic.com/images"
        let address = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "{STEAM_CLAN_IMAGE}", with: images).replacingOccurrences(of: "{STEAM_CLAN_LOC_IMAGE}", with: images)
        guard let url = URL(string: address), url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }
}
