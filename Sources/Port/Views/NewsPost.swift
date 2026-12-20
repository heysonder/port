import SwiftUI

/// What is open to read: one post, or everything a game's makers posted.
struct Reading: Equatable {
    let game: Int
    let name: String?
    var post: News?
    var posts: [News] = []
}

/// Reads posts. From a game's list a post leads back to the list.
struct NewsPanel: View {
    let reading: Reading
    @State private var chosen: News?
    @State private var showsAll = false

    private var post: News? { reading.post ?? chosen }
    private var updates: [News] { reading.posts.filter(\.isUpdate) }
    /// Some games post only news, or only updates; then there is nothing to choose.
    private var hasBoth: Bool { !updates.isEmpty && updates.count < reading.posts.count }

    var body: some View {
        PanelFrame {
            if let post { NewsPost(news: post, game: reading.name).id(post.id) } else { list }
        } buttons: {
            if chosen != nil { Button("Back") { chosen = nil }.buttonStyle(QuietButton(large: true)) }
            if let page = post?.page { Button("Open on Steam") { NSWorkspace.shared.open(page) }.buttonStyle(QuietButton(large: true)) }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(reading.name ?? "News").font(.system(size: 22, weight: .bold)).lineLimit(1)
                    Spacer()
                    if hasBoth {
                        Picker("Show", selection: $showsAll) {
                            Text("Updates").tag(false)
                            Text("All News").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
                ForEach(hasBoth && !showsAll ? updates : reading.posts) { post in PostRow(post: post) { chosen = post } }
            }
            .padding(18)
        }
        .frame(maxHeight: .infinity)
    }
}

private struct PostRow: View {
    let post: News
    let open: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                NewsArt(post: post, side: 400) { Theme.raised }
                    .frame(width: 112, height: 63).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(post.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    if let opening = post.opening { Text(opening).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).lineLimit(1) }
                    Text(post.date.formatted(.relative(presentation: .named))).font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Color.white.opacity(isHovering ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

/// A post from a game's makers, drawn here instead of on Steam's website.
struct NewsPost: View {
    @Environment(AppModel.self) private var model
    let news: News
    let game: String?
    @State private var pieces: [PostText.Piece] = []

    /// Posts often open with a picture of their own.
    private var opensWithPicture: Bool { if case .image = pieces.first { true } else { false } }

    var body: some View {
        Group {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if !opensWithPicture, !pieces.isEmpty, let image = news.image { PostPicture(url: image) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(news.title).font(.system(size: 24, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                        Text([game, news.date.formatted(date: .long, time: .omitted)].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 12.5)).foregroundStyle(Theme.dim)
                    }
                    .padding(.vertical, 6)
                    ForEach(blocks.indices, id: \.self) { index in
                        switch blocks[index] {
                        case .loose(let one): piece(one)
                        case .section(let title, let inside):
                            if model.settings.patchNoteCards { section(title, inside) } else {
                                piece(.heading(AttributedString(title), level: 2))
                                ForEach(inside.indices, id: \.self) { piece(inside[$0]) }
                            }
                        }
                    }
                }
                .textSelection(.enabled)
                .tint(.white)
                .padding(28)
            }
            .frame(maxHeight: .infinity)
        }
        .task(id: news.id) {
            let body = news.body
            pieces = await Task.detached(priority: .userInitiated) { PostText.pieces(of: body) }.value
        }
    }

    /// Patch notes come in sections ("Maps", "Misc"); each is drawn as a card of its own.
    private enum Block { case loose(PostText.Piece), section(String, [PostText.Piece]) }

    private var blocks: [Block] {
        var blocks: [Block] = []
        for piece in pieces {
            if case .heading(let text, let level) = piece, level <= 2 {
                blocks.append(.section(String(text.characters), []))
            } else if case .section(let title, let inside) = blocks.last, !Self.endsSection(piece) {
                blocks[blocks.count - 1] = .section(title, inside + [piece])
            } else {
                blocks.append(.loose(piece))
            }
        }
        return blocks
    }

    private static func endsSection(_ piece: PostText.Piece) -> Bool {
        switch piece { case .image, .video, .rule: true; default: false }
    }

    private func section(_ title: String, _ inside: [PostText.Piece]) -> some View {
        let lines = inside.compactMap { if case .item(let text, _, _) = $0 { text } else { nil } }
        let tagged = lines.contains { Self.kind(of: $0).0 != nil || Self.statedKind(of: String($0.characters)) != nil }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: Self.symbol(for: title)).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 28, height: 28)
                    .background(Self.tint(for: title).opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(title).font(.system(size: 16.5, weight: .bold)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 2)
            ForEach(inside.indices, id: \.self) { index in
                if case .heading(let text, _) = inside[index] {
                    Text(text).font(.system(size: 11.5, weight: .semibold)).textCase(.uppercase).kerning(0.6)
                        .foregroundStyle(.white.opacity(0.6)).padding(.top, index == 0 ? 0 : 8)
                } else if case .item(let text, let mark, let depth) = inside[index], mark == "•" {
                    change(text, depth: depth, tagged: tagged)
                } else {
                    piece(inside[index])
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1) }
        .padding(.top, 4)
    }

    /// A line of patch notes, with what kind of change it is as a coloured tag when it says so ("Fixed …").
    private func change(_ text: AttributedString, depth: Int, tagged: Bool) -> some View {
        let (kind, rest) = Self.kind(of: text)
        let shown = Self.withBoldName(rest)
        return HStack(alignment: .firstTextBaseline, spacing: 9) {
            if let kind {
                Text(kind.word).font(.system(size: 10.5, weight: .bold)).foregroundStyle(kind.color)
                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                    .background(kind.color.opacity(0.16), in: Capsule())
                    .frame(minWidth: 64, alignment: .leading)
            } else if tagged, let guess = Self.statedKind(of: String(text.characters)) {
                Text(guess.word).font(.system(size: 10.5, weight: .bold)).foregroundStyle(guess.color)
                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                    .background(guess.color.opacity(0.16), in: Capsule())
                    .frame(minWidth: 64, alignment: .leading)
            } else {
                Circle().fill(.white.opacity(0.35)).frame(width: 5, height: 5).frame(width: tagged ? 64 : 8, alignment: tagged ? .center : .leading).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            }
            words(shown)
        }
        .padding(.leading, CGFloat(depth - 1) * 20)
    }

    private struct Kind { let word: String; let color: Color }

    /// "Shadow Strike: now applies …": what the line is about, in bold.
    private static func withBoldName(_ text: AttributedString) -> AttributedString {
        let line = String(text.characters)
        guard let colon = line.firstIndex(of: ":"), line.distance(from: line.startIndex, to: colon) <= 40,
              !line[..<colon].contains("."), line[line.index(after: colon)...].first == " " else { return text }
        var bold = text
        let end = bold.characters.index(bold.startIndex, offsetBy: line.distance(from: line.startIndex, to: colon) + 1)
        bold[bold.startIndex..<end].inlinePresentationIntent = .stronglyEmphasized
        bold[bold.startIndex..<end].foregroundColor = .white
        return bold
    }

    /// A tag only from the line's own words, never a guess: the word just after "Name:" ("Shadow Strike: Fixed …"),
    /// or a line that is itself a kind of change ("Stability improvements.", "Bug fixes.").
    private static func statedKind(of line: String) -> Kind? {
        var text = line.lowercased()
        if let colon = text.firstIndex(of: ":"), text.distance(from: text.startIndex, to: colon) <= 40 {
            text = String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
        if let first = text.split(separator: " ").first.map({ String($0).trimmingCharacters(in: .punctuationCharacters) }),
           let found = verbs.first(where: { $0.0.contains(first) }) {
            return Kind(word: first.prefix(1).uppercased() + first.dropFirst(), color: found.1)
        }
        if text.hasSuffix("improvements.") || text.hasSuffix("improvements") || text.contains("optimizations") {
            return Kind(word: "Improved", color: verbs[3].1)
        }
        if text.hasSuffix("fixes.") || text.hasSuffix("fixes") { return Kind(word: "Fixed", color: verbs[0].1) }
        return nil
    }

    private static let verbs: [(Set<String>, Color)] = [
        (["fixed", "fix", "fixes"], Color(red: 0.42, green: 0.85, blue: 0.55)),
        (["added", "add", "adds", "new", "introduced"], Color(red: 0.45, green: 0.7, blue: 1)),
        (["removed", "remove", "removes", "deleted", "disabled"], Color(red: 1, green: 0.5, blue: 0.5)),
        (["adjusted", "changed", "updated", "tweaked", "improved", "increased", "decreased", "reduced", "reworked", "moved",
          "lowered", "raised", "rebalanced", "optimized", "enabled", "replaced"], Color(red: 1, green: 0.75, blue: 0.38)),
    ]

    private static func kind(of text: AttributedString) -> (Kind?, AttributedString) {
        let line = String(text.characters)
        guard let verb = line.split(separator: " ", maxSplits: 1).first.map(String.init) else { return (nil, text) }
        let word = verb.trimmingCharacters(in: .punctuationCharacters).lowercased()
        guard let found = verbs.first(where: { $0.0.contains(word) }) else { return (nil, text) }
        var rest = text
        var index = rest.characters.startIndex
        rest.characters.formIndex(&index, offsetBy: verb.count)
        while index < rest.characters.endIndex, rest.characters[index].isWhitespace { rest.characters.formIndex(after: &index) }
        guard index < rest.characters.endIndex else { return (nil, text) }
        rest.removeSubrange(rest.startIndex..<index)
        if let first = rest.characters.first, first.isLowercase {
            rest.replaceSubrange(rest.startIndex..<rest.characters.index(after: rest.startIndex), with: AttributedString(String(first).uppercased(), attributes: rest[rest.startIndex..<rest.characters.index(after: rest.startIndex)].runs.first!.attributes))
        }
        return (Kind(word: verb.prefix(1).uppercased() + verb.dropFirst().lowercased(), color: found.1), rest)
    }

    private static let topics: [(words: [String], symbol: String, tint: Color)] = [
        (["map"], "map.fill", .teal),
        (["major", "tournament", "champion", "event", "season"], "trophy.fill", .yellow),
        (["shop", "store", "item", "sticker", "case", "cosmetic", "skin"], "bag.fill", .pink),
        (["weapon", "gun"], "scope", .red),
        (["hero", "character", "agent"], "person.2.fill", .purple),
        (["gameplay", "game play", "balance", "mode"], "gamecontroller.fill", .indigo),
        (["audio", "sound", "music"], "speaker.wave.2.fill", .orange),
        (["ui", "hud", "interface", "menu"], "rectangle.on.rectangle", .blue),
        (["performance", "stability", "optimi", "network", "server"], "gauge.with.dots.needle.67percent", .green),
        (["hotfix", "patch", "update", "release note"], "wrench.and.screwdriver.fill", .mint),
        (["bug", "fix"], "ladybug.fill", .green),
        (["new", "feature"], "sparkles", .cyan),
    ]

    private static func topic(for title: String) -> (symbol: String, tint: Color) {
        let name = title.lowercased()
        let words = Set(name.split { !$0.isLetter }.map(String.init))
        let found = topics.first { $0.words.contains { word in word.count <= 3 ? words.contains(word) || words.contains(word + "s") : name.contains(word) } }
        return found.map { ($0.symbol, $0.tint) } ?? ("square.grid.2x2.fill", .gray)
    }

    private static func symbol(for title: String) -> String { topic(for: title).symbol }
    private static func tint(for title: String) -> Color { topic(for: title).tint }

    @ViewBuilder private func piece(_ piece: PostText.Piece) -> some View {
        switch piece {
        case .heading(let text, let level):
            Text(text).font(.system(size: level == 1 ? 20 : level == 2 ? 17 : 14.5, weight: level <= 2 ? .bold : .semibold))
                .foregroundStyle(level <= 2 ? .white : .white.opacity(0.92))
                .padding(.top, level <= 2 ? 14 : 4)
                .fixedSize(horizontal: false, vertical: true)
        case .text(let text): words(text)
        case .item(let text, let mark, let depth):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(mark ?? "").font(.system(size: 13.5)).monospacedDigit().foregroundStyle(Theme.dim).frame(minWidth: 14, alignment: .trailing)
                words(text)
            }
            .padding(.leading, CGFloat(depth - 1) * 20)
        case .image(let url): PostPicture(url: url)
        case .video(let url, let picture):
            Button { NSWorkspace.shared.open(url) } label: {
                ZStack {
                    if let picture { Picture(url: picture, side: 1250).aspectRatio(16 / 9, contentMode: .fit) } else { Theme.raised.frame(height: 90) }
                    Image(systemName: "play.fill").font(.system(size: 20)).foregroundStyle(.white)
                        .frame(width: 56, height: 56).background(.black.opacity(0.65), in: Circle())
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain).help("Play the video in your browser").accessibilityLabel("Play video")
        case .rule: Theme.line.frame(height: 1).padding(.vertical, 6)
        }
    }

    private func words(_ text: AttributedString) -> some View {
        Text(text).font(.system(size: 13.5)).lineSpacing(4).foregroundStyle(.white.opacity(0.85))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A post's own picture, or, for one posted without, the game's banner with its logo over it, as Steam's library shows.
struct NewsArt<Missing: View>: View {
    let post: News
    let side: Int
    @ViewBuilder let missing: Missing

    private var banner: URL? {
        Artwork.banner(for: post.game) ?? URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(post.game)/library_hero.jpg")
    }

    var body: some View {
        if let image = post.image {
            Picture(url: image, side: side, blur: 12) { missing }
        } else {
            ZStack {
                Picture(url: banner, side: side, blur: 12) { missing }
                LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
                if let logo = Artwork.logo(for: post.game) {
                    Picture(url: logo, side: side, contentMode: .fit, blur: 0) { Color.clear }
                        .padding(.horizontal, 22).padding(.vertical, 16)
                        .shadow(color: .black.opacity(0.5), radius: 8, y: 2)
                }
            }
        }
    }
}

/// A picture as wide as the post, in its own shape once that is known. Small ones keep their size.
private struct PostPicture: View {
    let url: URL
    @State private var image: CGImage?
    @State private var hasFailed = false

    private var key: String { "post \(url.absoluteString)" }

    var body: some View {
        Group {
            if let image = image ?? PictureStore.shown(key) {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .frame(maxWidth: image.width < 620 ? CGFloat(image.width) : .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else if !hasFailed {
                Skeleton().aspectRatio(16 / 9, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .task(id: url) {
            guard PictureStore.shown(key) == nil else { return }
            let loaded = await PictureStore.load(url, side: 1250)
            guard !Task.isCancelled else { return }
            if let loaded { PictureStore.keep(loaded, for: key); image = loaded } else { hasFailed = true }
        }
    }
}
