import SwiftUI

/// Finding something to play: the games the account already has, and what is popular on Steam.
struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results: [StoreGame] = []
    @State private var isSearching = false
    @State private var showsWholeLibrary = false

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Games on the account that aren't on this Mac, narrowed to what was typed.
    private var owned: [OwnedGame] {
        let here = Set(model.games.map(\.id)), pasted = Steam.appID(from: term)
        return (model.catalog?.games ?? []).filter { game in
            !here.contains(game.id) && (term.isEmpty || game.id == pasted || game.name.localizedCaseInsensitiveContains(term))
        }
    }

    var body: some View {
        ZStack {
            // Kept underneath while a game is open, so going back returns to the same place.
            ScrollView {
                if term.isEmpty { browse } else { found }
            }
            .opacity(model.previewing == nil ? 1 : 0)
            .allowsHitTesting(model.previewing == nil)
            .accessibilityHidden(model.previewing != nil)
            if let game = model.previewing { GamePage(game: .notInstalled(game.id, game.name), offer: game).id(game.id) }
        }
        .navigationTitle("Discover")
        .searchable(text: $query, placement: .toolbar, prompt: "Search Steam")
        .toolbar {
            if model.previewing != nil || model.settings.libraryStyle == .grid {
                ToolbarItem(placement: .navigation) {
                    Button { if model.previewing != nil { model.previewing = nil } else { model.isDiscovering = false } } label: { Label("Back", systemImage: "chevron.left") }
                        .help("Back")
                }
            }
        }
        .task { await model.loadDiscover() }
        .task(id: term) { await search() }
        .onChange(of: term) { if !term.isEmpty { model.previewing = nil } }
    }

    private var browse: some View {
        LazyVStack(alignment: .leading, spacing: 34) {
            if let shelves = model.shelves {
                if let first = shelves.first { shelf(first, width: 420) }
                library
                ForEach(shelves.dropFirst()) { shelf($0, width: 260) }
                if shelves.isEmpty {
                    Text("Steam's store can't be reached right now.").font(.system(size: 13)).foregroundStyle(Theme.dim).padding(.horizontal, 24)
                }
            } else {
                placeholder(width: 420)
                library
                placeholder(width: 260)
            }
        }
        .padding(.top, 16).padding(.bottom, 64)
    }

    @ViewBuilder private var library: some View {
        if !owned.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    title("Ready to Install")
                    Text("In your Steam library").font(.system(size: 12)).foregroundStyle(Theme.dim)
                    Spacer()
                    Button(showsWholeLibrary ? "Show Less" : "Show All \(owned.count)") { showsWholeLibrary.toggle() }
                        .buttonStyle(.plain).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
                .padding(.horizontal, 24)
                if showsWholeLibrary {
                    LazyVGrid(columns: Self.posters, alignment: .leading, spacing: 22) { ForEach(owned) { poster($0) } }
                        .padding(.horizontal, 24)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 16) { ForEach(owned) { poster($0).frame(width: 140) } }
                            .padding(.horizontal, 24)
                    }
                }
            }
        }
    }

    private static let posters = [GridItem(.adaptive(minimum: 130, maximum: 170), spacing: 16)]

    private var found: some View {
        let shown = Set(owned.map(\.id)), others = results.filter { !shown.contains($0.id) }
        return VStack(alignment: .leading, spacing: 30) {
            if !owned.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    title("Ready to Install")
                    LazyVGrid(columns: Self.posters, alignment: .leading, spacing: 22) { ForEach(owned) { poster($0) } }
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                title("On Steam")
                if others.isEmpty {
                    Text(isSearching ? "Searching…" : "Nothing found.").font(.system(size: 13)).foregroundStyle(Theme.dim)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 16)], alignment: .leading, spacing: 22) {
                    ForEach(others) { wide($0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 64)
    }

    private func shelf(_ shelf: Store.Shelf, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            title(shelf.title).padding(.horizontal, 24)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) { ForEach(shelf.games) { wide($0).frame(width: width) } }
                    .padding(.horizontal, 24)
            }
        }
    }

    private func placeholder(width: CGFloat) -> some View {
        HStack(spacing: 16) {
            ForEach(0..<6, id: \.self) { _ in
                Skeleton().frame(width: width, height: width * 353 / 616).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(.leading, 24).padding(.top, 33)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()
    }

    private func title(_ text: String) -> some View { Text(text).font(.system(size: 17, weight: .semibold)) }

    private func poster(_ game: OwnedGame) -> some View {
        ArtCard(name: game.name, art: game.poster, ratio: 2 / 3, side: 480) {
            model.preview(game)
        } caption: {
            Text(game.sizeLabel ?? " ").font(Theme.mono(10.5)).foregroundStyle(Theme.dim)
        }
    }

    private func wide(_ game: StoreGame) -> some View {
        ArtCard(name: game.name, art: game.capsule, ratio: 616 / 353, side: 860) {
            model.previewing = game
        } caption: {
            HStack(spacing: 6) {
                if model.games.contains(where: { $0.id == game.id }) {
                    Text("On this Mac")
                } else if model.catalog?.licensed.contains(game.id) == true {
                    Text("In your library")
                } else {
                    if let discount = game.discount, discount > 0 { Text("−\(discount)%").fontWeight(.semibold).foregroundStyle(Theme.live) }
                    Text(game.isFree ? "Free" : game.price ?? "Not out yet")
                }
                if let reviews = game.reviews {
                    Text("·")
                    Text(reviews).lineLimit(1)
                }
            }
            .font(.system(size: 11.5)).foregroundStyle(Theme.dim)
        }
    }

    private func search() async {
        let term = term
        guard term.count >= 2 else { results = []; isSearching = false; return }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(300))   // wait for a pause in typing
        guard !Task.isCancelled else { return }
        let found = if let id = Steam.appID(from: term) { await Store.games([id], filtered: false) } else { await Store.search(term) }
        guard !Task.isCancelled else { return }
        results = found
        isSearching = false
    }
}

/// A picture with a name and a line under it, which opens something.
private struct ArtCard<Caption: View>: View {
    let name: String
    let art: URL?
    let ratio: CGFloat
    let side: Int
    let open: () -> Void
    @ViewBuilder let caption: Caption
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .aspectRatio(ratio, contentMode: .fit)
                    .overlay {
                        Picture(url: art, side: side, blur: 20) {
                            Theme.raised.overlay {
                                Text(name).font(Theme.mono(11, .semibold)).foregroundStyle(Theme.dim).multilineTextAlignment(.center).padding(8)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(isHovering ? 0.35 : 0.08), lineWidth: 1) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                    caption
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
