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
                Picture(url: post.image, side: 400, blur: 12)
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
                    ForEach(pieces.indices, id: \.self) { piece(pieces[$0]) }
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

    @ViewBuilder private func piece(_ piece: PostText.Piece) -> some View {
        switch piece {
        case .heading(let text, let level):
            Text(text).font(.system(size: level == 1 ? 20 : level == 2 ? 17 : 15, weight: .semibold)).padding(.top, 10)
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
