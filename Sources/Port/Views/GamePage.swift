import SwiftUI

/// One game, in place of the grid: its banner, what it is, and what you have done in it.
struct GamePage: View {
    @Environment(AppModel.self) private var model
    let game: Game
    /// What the store says, for a game that isn't installed: the page then offers it instead of playing it.
    var offer: StoreGame?
    /// Opens with More Info showing, for rendering the page to an image.
    var startsExpanded = false
    @State private var details = GameDetails()
    @State private var banner: CGImage?
    /// How far out of focus the banner is; it sharpens as it arrives.
    @State private var bannerBlur: CGFloat = 0
    @State private var logo: CGImage?
    /// The banner and title have been looked for, so if they are missing there are none.
    @State private var hasLookedForArt = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var accent = GameAccent.plain
    @State private var gameplay: Gameplay?
    @State private var showsMore = false
    @State private var confirmsUninstall = false

    private var state: AppModel.GameState? { model.states[game.id] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                VStack(alignment: .leading, spacing: 26) {
                    actions
                    if let summary = details.summary {
                        Text(summary)
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .frame(maxWidth: 640, alignment: .leading)
                    }
                    if offer?.mayNotRun == true {
                        Label("This one may not run in Port. Steam says it doesn't work on the Steam Deck, which runs Windows games in a similar way.", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12.5)).foregroundStyle(.yellow.opacity(0.85))
                            .frame(maxWidth: 640, alignment: .leading)
                    }
                    divider
                    facts
                    if showsMore { more }
                    if details.achievements > 0 {
                        divider
                        achievements
                    }
                    if !allBadges.isEmpty {
                        divider
                        badges
                    }
                }
                .padding(.horizontal, 32).padding(.top, 22).padding(.bottom, 36)
            }
        }
        .toolbarBackground(.visible, for: .windowToolbar)   // the bar stays, with the banner behind it
        .confirmationDialog("Uninstall \(game.name)?", isPresented: $confirmsUninstall) {
            Button("Uninstall", role: .destructive) { model.delete(game) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes its \(game.sizeLabel) of files from this Mac. You can install it again from Port.")
        }
        .task(id: game.id) {
            showsMore = startsExpanded
            gameplay = nil
            await loadArt()
            accent = await GameAccent.load(for: game.id, orFrom: banner)
            details = await GameDetails.load(for: game.id)
        }
        .onChange(of: state) { old, new in   // playing changes the playtime and achievements
            if old != nil, new == nil { Task { details = await GameDetails.load(for: game.id) } }
        }
    }

    private static let bannerHeight: CGFloat = 300

    private var header: some View {
        picture
            .overlay { reflection.offset(y: -Self.bannerHeight) }
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: Theme.background, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                title.padding(.horizontal, 32).padding(.bottom, 10)
            }
    }

    /// The banner flipped over, above itself, so the toolbar has it behind instead of black. It is sharp where it
    /// meets the banner and blurs more and more going up. Apple's own backgroundExtensionEffect is meant for this,
    /// but draws nothing in this window.
    private var reflection: some View {
        picture
            .overlay { blurred(radius: 5, from: 0, to: 0.06) }
            .overlay { blurred(radius: 12, from: 0.04, to: 0.12) }
            .overlay { blurred(radius: 24, from: 0.09, to: 0.18) }
            .clipped()
            .scaleEffect(y: -1)
            .accessibilityHidden(true)
    }

    /// The banner blurred, fading in between two heights.
    private func blurred(radius: CGFloat, from start: CGFloat, to end: CGFloat) -> some View {
        picture.blur(radius: radius, opaque: true)
            .mask { LinearGradient(stops: [.init(color: .clear, location: start), .init(color: .black, location: end)], startPoint: .top, endPoint: .bottom) }
    }

    private func loadArt() async {
        let id = game.id, key = "banner \(id)", logoKey = "logo \(id)"
        if let shown = PictureStore.shown(key) {
            (banner, logo, bannerBlur, hasLookedForArt) = (shown, PictureStore.shown(logoKey), 0, true)
            return
        }
        (banner, logo, hasLookedForArt) = (nil, nil, false)
        async let wide = PictureStore.load(Artwork.banner(for: id) ?? offer?.banner, side: 2400)
        async let title = PictureStore.load(Artwork.logo(for: id) ?? (offer == nil ? nil : URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/logo.png")), side: 900)
        let (newBanner, newLogo) = await (wide, title)
        guard !Task.isCancelled else { return }
        if let newBanner { PictureStore.keep(newBanner, for: key) }
        if let newLogo { PictureStore.keep(newLogo, for: logoKey) }
        bannerBlur = reduceMotion ? 0 : 36
        (banner, logo, hasLookedForArt) = (newBanner, newLogo, true)
        guard !reduceMotion else { return }
        try? await Task.sleep(for: .milliseconds(30))
        withAnimation(.easeOut(duration: 0.8)) { bannerBlur = 0 }
    }

    private var picture: some View {
        Color.clear
            .frame(height: Self.bannerHeight)
            .overlay {
                if let banner {
                    Image(decorative: banner, scale: 1).resizable().aspectRatio(contentMode: .fill)
                        .blur(radius: bannerBlur, opaque: true)
                } else if hasLookedForArt {
                    Theme.raised
                } else {
                    Skeleton()
                }
            }
            .clipped()
            .allowsHitTesting(false)
    }

    @ViewBuilder private var title: some View {
        if let logo {
            Image(decorative: logo, scale: 1).resizable().aspectRatio(contentMode: .fit)
                .frame(maxWidth: 320, maxHeight: 120, alignment: .bottomLeading)
                .shadow(color: .black.opacity(0.5), radius: 12)
                .blur(radius: bannerBlur / 3)
                .accessibilityElement().accessibilityLabel(game.name)
        } else if hasLookedForArt {
            Text(game.name).font(.system(size: 32, weight: .bold)).lineLimit(2)
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if let offer { self.offer(offer) } else {
            switch state {
            case .playing:
                Button("Return to Game") { model.play(game) }.buttonStyle(SolidButton(accent: accent))
                Button("Quit Game") { model.quit(game) }.buttonStyle(QuietButton(large: true))
            case .stuck:
                Button("Try Again") { model.restart(game) }.buttonStyle(SolidButton(accent: accent))
                Button("Quit Game") { model.quit(game) }.buttonStyle(QuietButton(large: true))
                Text("It got stuck while starting.").font(.system(size: 13)).foregroundStyle(Theme.dim)
            case .starting(let message):
                ProgressView().controlSize(.small)
                Text(message).font(.system(size: 13, weight: .medium))
                Button("Cancel") { model.quit(game) }.buttonStyle(QuietButton(large: true))
            case nil:
                Button("Play") { model.play(game) }.buttonStyle(SolidButton(accent: accent)).disabled(!game.isInstalled)
                if let status = game.downloadStatus { Text(status).font(.system(size: 13)).foregroundStyle(Theme.dim).monospacedDigit() }
            }
            }
            Button(showsMore ? "Less Info" : "More Info") {
                withAnimation(.easeOut(duration: 0.18)) { showsMore.toggle() }
            }
            .buttonStyle(QuietButton(large: true))
            .help("How it plays, screenshots and features")
            Spacer(minLength: 0)
        }
    }

    private var owned: OwnedGame? { model.catalog?.games.first { $0.id == game.id } }

    /// Installing, getting or buying, whichever applies.
    @ViewBuilder private func offer(_ offer: StoreGame) -> some View {
        let style = SolidButton(accent: accent)
        if model.games.contains(where: { $0.id == offer.id }) {
            Button("Open") { model.viewing = offer.id }.buttonStyle(style).help("It's already on this Mac")
        } else if let owned {
            Button("Install") { model.install(owned) }.buttonStyle(style)
                .help(model.states.isEmpty ? "Downloads it to this Mac" : "The download starts when you quit your game")
        } else if model.adding == offer.id {
            ProgressView().controlSize(.small)
            Text("Adding to your Steam account…").font(.system(size: 13, weight: .medium))
        } else if offer.isFree {
            Button("Get") { model.get(offer) }.buttonStyle(style).disabled(model.adding != nil)
                .help("Adds it to your Steam account and installs it")
        } else if model.catalog?.licensed.contains(offer.id) == true {
            Button("Install") { model.install(offer.id) }.buttonStyle(style).help("Opens in Steam")
        } else if let page = offer.storePage {
            Button(offer.price.map { "Buy for \($0)" } ?? "View on Steam") { NSWorkspace.shared.open(page) }.buttonStyle(style).help("Opens Steam's store in your browser")
        }
    }

    private var facts: some View {
        let rows: [(String, String?)] = [
            ("Time played", details.playtime),
            ("Last played", details.lastPlayed?.formatted(.relative(presentation: .named))),
            ("Reviews", offer?.reviews),
            ("Size", offer == nil ? nil : owned?.sizeLabel),
            (Self.onThisMac, game.sizeOnDisk > 0 ? game.sizeLabel : nil),
            ("Genre", joined(details.genres)),
        ] + makers + [
            (details.isUnreleased ? "Coming" : "Released", details.released),
        ]
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 20, alignment: .topLeading)], alignment: .leading, spacing: 18) {
            ForEach(rows.filter { $0.1 != nil }, id: \.0) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.0).font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                    if row.0 == Self.onThisMac {
                        storage(row.1 ?? "")
                    } else {
                        Text(row.1 ?? "").font(.system(size: 13, weight: .medium)).lineLimit(2)
                    }
                }
            }
        }
    }

    /// Who made it and who published it, as one when they are the same.
    private var makers: [(String, String?)] {
        if !details.developers.isEmpty, Set(details.developers) == Set(details.publishers) {
            return [("Made by", joined(details.developers))]
        }
        return [(details.developers.count > 1 ? "Developers" : "Developer", joined(details.developers)),
                (details.publishers.count > 1 ? "Publishers" : "Publisher", joined(details.publishers))]
    }

    private static let onThisMac = "On this Mac"

    /// The game's size, which opens what can be done with its files.
    private func storage(_ size: String) -> some View {
        Menu {
            Button("Show in Finder") { model.reveal(game.folder) }
            Divider()
            Button("Uninstall…", role: .destructive) { confirmsUninstall = true }
                .disabled(!model.states.isEmpty)   // not while a game is open
        } label: {
            HStack(spacing: 5) {
                Text(size).font(.system(size: 13, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.dim)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Show the game's files, or uninstall it")
    }

    private var divider: some View { Theme.line.frame(height: 1) }

    private var allBadges: [Badge] { (game.usesMetalFX ? [Badge.metalFX] : []) + (details.isUnreleased ? [Badge.unreleased] : []) + Badge.all(for: details.features) }

    /// What the game can do, as a row of badges.
    private var badges: some View {
        BadgeFlow(spacing: 8) { ForEach(allBadges) { BadgeView(badge: $0) } }
    }

    /// How the game works, for someone deciding what to play.
    private var more: some View {
        VStack(alignment: .leading, spacing: 26) {
            divider
            if !details.screenshots.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(details.screenshots, id: \.self) { url in
                            Picture(url: url, side: 900)
                                .frame(width: 356, height: 200)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .frame(height: 200)
            }
            if let gameplay {
                section("How It Plays") {
                    prose(gameplay.text)
                    Link("From Wikipedia, CC BY-SA", destination: gameplay.page)
                        .font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                }
            }
            if gameplay != nil, details.about != nil { divider }
            if let about = details.about { section("From the Store") { prose(about) } }
            if let store = URL(string: "https://store.steampowered.com/app/\(game.id)") {
                Link("See more on Steam…", destination: store)
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                    .help("Open the game's store page")
            }
        }
        .task(id: game.id) { gameplay = await Gameplay.load(for: game.id) }
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 15, weight: .semibold))
            content()
        }
        .frame(maxWidth: 640, alignment: .leading)
    }

    private func prose(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13)).foregroundStyle(.white.opacity(0.75)).lineSpacing(4)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var achievements: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Achievements").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(details.achieved) of \(details.achievements)").font(Theme.mono(11)).foregroundStyle(Theme.dim)
            }
            ProgressView(value: Double(details.achieved), total: Double(details.achievements)).tint(.white)
            ForEach(details.highlights.prefix(4)) { item in
                HStack(spacing: 12) {
                    Picture(url: item.image, side: 128, blur: 8)
                        .frame(width: 36, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.system(size: 13, weight: .medium))
                        if !item.detail.isEmpty {
                            Text(item.detail).font(.system(size: 11.5)).foregroundStyle(Theme.dim).lineLimit(2)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 640, alignment: .leading)
    }

    private func joined(_ names: [String]) -> String? { names.isEmpty ? nil : names.joined(separator: ", ") }
}
