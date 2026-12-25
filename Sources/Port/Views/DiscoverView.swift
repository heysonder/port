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
        return model.ownedGames.filter { game in
            !here.contains(game.id) && (term.isEmpty || game.id == pasted || game.name.localizedCaseInsensitiveContains(term))
        }
    }

    var body: some View {
        ZStack {
            // Kept underneath while a game is open, so going back returns to the same place.
            ScrollView {
                if term.isEmpty { browse } else { found }
            }
            .opacity(isCovered ? 0 : 1)
            .allowsHitTesting(!isCovered)
            .accessibilityHidden(isCovered)
            if let sale = openSale {
                SalePage(sale: sale)
                    .opacity(model.previewing == nil ? 1 : 0)
                    .allowsHitTesting(model.previewing == nil)
                    .accessibilityHidden(model.previewing != nil)
            }
            if let game = model.previewing { GamePage(game: .notInstalled(game.id, game.name), offer: game).id(game.id) }
        }
        .navigationTitle(model.previewing == nil ? openSale?.name ?? "Discover" : "Discover")
        .searchable(text: $query, placement: .toolbar, prompt: "Search Steam")
        .toolbar {
            if model.previewing != nil || openSale != nil || model.settings.libraryStyle == .grid {
                ToolbarItem(placement: .navigation) {
                    Button { if model.previewing != nil { model.previewing = nil } else if openSale != nil { model.isBrowsingSale = false } else { model.isDiscovering = false } } label: { Label("Back", systemImage: "chevron.left") }
                        .help("Back")
                }
            }
        }
        .task { await model.loadDiscover() }
        .task(id: term) { await search() }
        .onChange(of: term) { if !term.isEmpty { (model.previewing, model.isBrowsingSale) = (nil, false) } }
    }

    /// The sale whose page is showing, over the rows.
    private var openSale: Store.Sale? { model.isBrowsingSale && term.isEmpty ? model.sale : nil }
    private var isCovered: Bool { model.previewing != nil || openSale != nil }

    private var browse: some View {
        LazyVStack(alignment: .leading, spacing: 34) {
            if let shelves = model.shelves {
                if let first = shelves.first { shelf(first, width: 420) }
                library
                ForEach(model.stores.connected.filter { $0.program != nil }, id: \.kind) { LauncherRow(store: $0).padding(.horizontal, 24) }
                ForEach(shelves.dropFirst()) { row in
                    shelf(row, width: 260)
                    if row.title == Store.onSale, let sale = model.sale {
                        SaleCard(sale: sale) { model.isBrowsingSale = true }.padding(.horizontal, 24)
                    }
                }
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
                    Text(model.stores.connected.isEmpty ? "In your Steam library" : "In your libraries").font(.system(size: 12)).foregroundStyle(Theme.dim)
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

    private func shelf(_ shelf: Store.Shelf, width: CGFloat) -> some View { ShelfRow(shelf: shelf, width: width) }
    private func placeholder(width: CGFloat) -> some View { ShelfPlaceholder(width: width) }
    private func title(_ text: String) -> some View { ShelfTitle(text: text) }

    private func poster(_ game: OwnedGame) -> some View {
        ArtCard(name: game.name, ratio: 2 / 3) {
            model.preview(game)
        } art: {
            Picture(url: game.poster, side: 480, blur: 20) { ArtName(name: game.name) }.storeTag(game.id, game.name)
        } caption: {
            Text(game.sizeLabel ?? " ").font(Theme.mono(10.5)).foregroundStyle(Theme.dim)
        }
    }

    private func wide(_ game: StoreGame) -> some View { StoreCard(game: game) { model.previewing = game } }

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

private struct ShelfTitle: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 17, weight: .semibold)) }
}

/// A named row of store games, scrolled sideways.
private struct ShelfRow: View {
    @Environment(AppModel.self) private var model
    let shelf: Store.Shelf
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ShelfTitle(text: shelf.title).padding(.horizontal, 24)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(shelf.games) { game in StoreCard(game: game) { model.previewing = game }.frame(width: width) }
                }
                .padding(.horizontal, 24)
            }
        }
    }
}

/// Where a row is about to be.
private struct ShelfPlaceholder: View {
    let width: CGFloat

    var body: some View {
        HStack(spacing: 16) {
            ForEach(0..<6, id: \.self) { _ in
                Skeleton().frame(width: width, height: width * 353 / 616).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(.leading, 24).padding(.top, 33)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()
    }
}

/// The sale that is on across Steam: its own picture, as wide as the page, which opens its deals.
private struct SaleCard: View {
    let sale: Store.Sale
    let open: () -> Void
    @State private var isHovering = false
    /// The picture is light where the button sits, as snow or sand is: the glass and its words then go light and dark to match.
    @State private var isOverBright = false
    private static let ratio: CGFloat = 2.8

    var body: some View {
        Button(action: open) {
            Color.clear
                .aspectRatio(Self.ratio, contentMode: .fit)   // the shape of Port's own pictures; the name and dates on Steam's fit in this much of its middle
                .overlay {
                    Picture(url: sale.picture, side: 1960) {
                        LinearGradient(colors: [Color(red: 0.16, green: 0.22, blue: 0.42), Color(red: 0.36, green: 0.18, blue: 0.40)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay { Text(sale.name).font(.system(size: 34, weight: .bold)) }
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 6) {
                        Text("Browse the Deals")
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .modifier(SaleButtonGlass(isHovering: isHovering, isOverBright: isOverBright))
                    .padding(16)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(isHovering ? 0.35 : 0.08), lineWidth: 1) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 980)
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(sale.name). Browse the deals.")
        .task(id: sale.picture) {
            guard let image = await PictureStore.load(sale.picture, side: 1960) else { return }
            isOverBright = Self.brightness(underButtonOf: image) > 0.55
        }
    }

    /// How light the picture is in its bottom left corner, where the button is, from 0 to 1. The card shows the
    /// middle of a picture that is taller than itself.
    private static func brightness(underButtonOf image: CGImage) -> Double {
        let width = CGFloat(image.width), shown = min(CGFloat(image.height), width / ratio), top = (CGFloat(image.height) - shown) / 2
        let corner = CGRect(x: width * 0.02, y: top + shown * 0.76, width: width * 0.2, height: shown * 0.18).integral
        var pixels = [UInt8](repeating: 0, count: 4 * 4 * 4)
        guard let part = image.cropping(to: corner),
              let context = CGContext(data: &pixels, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return 0 }
        context.interpolationQuality = .medium
        context.draw(part, in: CGRect(x: 0, y: 0, width: 4, height: 4))
        let sum = stride(from: 0, to: pixels.count, by: 4).reduce(0.0) { $0 + 0.2126 * Double(pixels[$1]) + 0.7152 * Double(pixels[$1 + 1]) + 0.0722 * Double(pixels[$1 + 2]) }
        return sum / 16 / 255
    }
}

/// Liquid Glass under the words on the sale's card: light glass and dark words over a light part of the picture,
/// dark glass and white words over a dark one. Before macOS 26, a dark capsule.
private struct SaleButtonGlass: ViewModifier {
    let isHovering: Bool
    let isOverBright: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.foregroundStyle(isOverBright ? Color.black.opacity(0.85) : Color.white)
                .glassEffect(.regular.interactive(), in: Capsule()).brightness(isHovering ? (isOverBright ? -0.05 : 0.06) : 0)
                .environment(\.colorScheme, isOverBright ? .light : .dark)
        } else {
            content.foregroundStyle(.white).background(.black.opacity(isHovering ? 0.75 : 0.55), in: Capsule())
        }
    }
}

/// A sale's deals, a row for each kind of game, with the kinds along the top to jump to one.
private struct SalePage: View {
    @Environment(AppModel.self) private var model
    let sale: Store.Sale

    var body: some View {
        ScrollViewReader { page in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 34) {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(sale.name).font(.system(size: 26, weight: .bold))
                            Text("Games for Windows that are marked down on Steam right now.").font(.system(size: 13)).foregroundStyle(Theme.dim)
                        }
                        .padding(.horizontal, 24)
                        if let shelves = model.saleShelves, !shelves.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(shelves) { shelf in
                                        Button { withAnimation(.easeInOut(duration: 0.35)) { page.scrollTo(shelf.id, anchor: .top) } } label: {
                                            Text(shelf.title)
                                                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                                                .padding(.horizontal, 12).padding(.vertical, 6)
                                                .background { Capsule().fill(Color.white.opacity(0.08)) }
                                                .contentShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 24)
                            }
                        }
                    }
                    if let shelves = model.saleShelves {
                        ForEach(shelves) { ShelfRow(shelf: $0, width: $0.id == shelves.first?.id ? 340 : 260).id($0.id) }
                        if shelves.isEmpty {
                            Text("Steam's store can't be reached right now.").font(.system(size: 13)).foregroundStyle(Theme.dim).padding(.horizontal, 24)
                        }
                    } else {
                        ShelfPlaceholder(width: 340)
                        ShelfPlaceholder(width: 260)
                    }
                }
                .padding(.top, 16).padding(.bottom, 64)
            }
        }
        .task { await model.loadSale() }
    }
}
