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
    @State private var accent = GameAccent.plain
    @State private var gameplay: Gameplay?
    @State private var report: PlayReport?
    @State private var posts: [News] = []
    @State private var showsMore = false
    @State private var confirmsUninstall = false

    private var state: AppModel.GameState? { model.states[game.id] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GameBanner(id: game.id, name: game.name, remote: offer?.banner, isOffer: offer != nil) { banner in
                    Task { await GameAccent.fadeIn(for: game.id, orFrom: banner) { accent = $0 } }
                }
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
                    if let warning { notice(warning) }
                    divider
                    facts
                    if showsMore { more }
                    if details.achievements > 0 {
                        divider
                        achievements
                    }
                    if !allBadges.isEmpty || rating != nil {
                        divider
                        badges
                    }
                }
                .padding(.horizontal, 32).padding(.top, 22).padding(.bottom, 36)
            }
        }
        .onAppear { if let known = GameAccent.known[game.id] { accent = known } }
        .takesMods(for: game, when: offer == nil && game.isInstalled)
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
            report = PlayReport.load(for: game.id)
            details = await GameDetails.load(for: game.id)
        }
        .task(id: game.id) { await model.mods.look(at: game) }
        .task(id: game.id) {
            posts = News.kept(for: game.id) ?? []   // shown at once when it was fetched before
            let found = await News.recentPosts(of: game.id)
            if !Task.isCancelled, found != posts { withAnimation(.easeOut(duration: 0.2)) { posts = found } }
        }
        .onChange(of: state) { old, new in   // playing changes the playtime and achievements
            if old != nil, new == nil { report = PlayReport.load(for: game.id) }
            if old != nil, new == nil { Task { details = await GameDetails.load(for: game.id) } }
        }
    }

    /// Why the game may not run here, when there is something that says so.
    private var warning: StoreWarning? {
        if let found = Stores.shelf(for: game.id)?.warning(about: game) { return found }
        guard offer?.mayNotRun == true else { return nil }
        return StoreWarning(title: "This one may not run in Port", detail: "Steam says it doesn't work on the Steam Deck, which runs Windows games in a similar way.")
    }

    /// Laid out like StuckNotice, but in the page's own grays: it is something to know, not something that went wrong.
    private func notice(_ warning: StoreWarning) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.warning)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(warning.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.95))
                Text(warning.detail)
                    .font(.system(size: 12)).foregroundStyle(Theme.dim).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
        .frame(maxWidth: 640, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 12) {
            StuckNotice(game: game)
            HStack(spacing: 10) {
                if let offer { self.offer(offer) }
                else if game.store != .steam, !game.isInstalled { StoreDownload(game: game, accent: accent) }
                else { LaunchButtons(game: game, accent: accent) }
                if let store = model.stores.store(of: game.id), store.program != nil {
                    Button("Open \(store.kind.title)") { model.openLauncher(of: store) }.buttonStyle(QuietButton(large: true))
                }
                if game.store == .steam {   // where all of it comes from
                    Button(showsMore ? "Less Info" : "More Info") {
                        withAnimation(.easeOut(duration: 0.18)) { showsMore.toggle() }
                    }
                    .buttonStyle(QuietButton(large: true))
                    .help("How it plays, screenshots and features")
                }
                Spacer(minLength: 0)
                if !posts.isEmpty {
                    let hasUpdates = posts.contains(where: \.isUpdate)
                    Button(hasUpdates ? "Updates" : "News") {
                        model.open(.news(Reading(game: game.id, name: game.name, posts: posts)))
                    }
                    .buttonStyle(QuietButton(large: true)).transition(.opacity)
                    .help(hasUpdates ? "What changed in the game, and other news from its makers" : "What its makers have posted")
                }
            }
            .animation(.snappy(duration: 0.3), value: model.states[game.id])
            if let title = launcherToMeet {
                Text("\(title) opens too, and starts the game. The first time, it may ask you to sign in.")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim)
            }
            if model.confirmingInSteam == game.id, !model.games.contains(where: { $0.id == game.id }) {
                Text("Steam needs you to confirm this one. Click Install in its window.")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim).transition(.opacity)
            }
        }
    }

    /// The launcher a game comes with, until the game has been played once.
    private var launcherToMeet: String? {
        guard game.isInstalled, details.lastPlayed == nil, let store = model.stores.store(of: game.id), store.program != nil else { return nil }
        return store.kind.title
    }

    private var owned: OwnedGame? { model.ownedGames.first { $0.id == game.id } }

    /// Installing, getting or buying, whichever applies.
    @ViewBuilder private func offer(_ offer: StoreGame) -> some View {
        let style = SolidButton(accent: accent)
        if model.games.contains(where: { $0.id == offer.id }) {
            Button("Open") { model.viewing = offer.id }.buttonStyle(style).help("It's already on this Mac")
        } else if let owned {
            Button("Install") { model.install(owned) }.buttonStyle(style)
                .disabled(Stores.shelf(for: owned.id)?.cantRun(owned.name) == true)
                .help(model.states.isEmpty || owned.store != .steam ? "Downloads it to this Mac" : "The download starts when you quit your game")
        } else if model.adding == offer.id {
            Button {} label: { BusyLabel(text: "Adding to Your Account…", isBusy: true, color: accent.text) }.buttonStyle(style)
        } else if model.catalog?.licensed.contains(offer.id) == true {
            Button("Install") { if let game = OwnedGame(licensed: offer) { model.install(game) } else { model.install(offer.id) } }
                .buttonStyle(style).help("It's on your Steam account. Downloads it to this Mac")
        } else if offer.isFree {
            Button("Get") { model.get(offer) }.buttonStyle(style).disabled(model.adding != nil)
                .help("Adds it to your Steam account and installs it")
        } else if let page = offer.storePage {
            if let price = offer.price, let discount = offer.discount, discount > 0, let was = offer.originalPrice {
                // On sale: the cut at the button's green end, then what it cost before, crossed out, and what it costs now.
                Button { NSWorkspace.shared.open(page) } label: {
                    HStack(spacing: 7) {
                        Text("Buy")
                        Text(was).fontWeight(.medium).strikethrough().opacity(0.55)
                        Text(price)
                    }
                }
                .buttonStyle(SaleBuyButton(accent: accent, discount: discount)).help("Opens Steam's store in your browser")
                .accessibilityLabel("Buy for \(price). \(discount) percent off, was \(was).")
            } else {
                Button(offer.price.map { "Buy for \($0)" } ?? "View on Steam") { NSWorkspace.shared.open(page) }.buttonStyle(style).help("Opens Steam's store in your browser")
            }
        }
    }

    private var facts: some View {
        let rows: [(String, String?)] = [
            ("Time played", details.playtime),
            ("Store", game.store == .steam ? nil : game.store.title),
            ("Last played", details.lastPlayed?.formatted(.relative(presentation: .named))),
            ("Reviews", offer?.reviews),
            ("Size", offer == nil ? nil : owned?.sizeLabel),
            (Self.onThisMac, game.sizeOnDisk > 0 ? game.sizeLabel : nil),
            (Self.mods, offer == nil && game.sizeOnDisk > 0 ? model.mods.summary(for: game.id) : nil),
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
                    } else if row.0 == Self.mods {
                        modsButton(row.1 ?? "")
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
    private static let mods = "Mods"

    /// How many mods the game has, which opens them.
    private func modsButton(_ summary: String) -> some View {
        Button { model.open(.mods(game)) } label: {
            HStack(spacing: 5) {
                Text(summary).font(.system(size: 13, weight: .medium))
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.dim)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Add mods, or turn them on and off")
    }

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

    /// Yours if you gave one, or else what Port measured. Nothing until there is either.
    private var rating: PlayRating? { offer == nil ? model.settings.ratings[game.id] ?? report?.rating : nil }

    private var allBadges: [Badge] { (game.usesMetalFX ? [Badge.metalFX] : []) + (details.isUnreleased ? [Badge.unreleased] : []) + Badge.all(for: details.features) }

    /// What the game can do, as a row of badges.
    private var badges: some View {
        BadgeFlow(spacing: 8) {
            if let rating { RatingBadge(game: game, rating: rating, report: report) }
            ForEach(allBadges) { BadgeView(badge: $0) }
        }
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

    /// Opens the whole list, which a click on one of these opens at that one.
    private var achievements: some View {
        VStack(alignment: .leading, spacing: 12) {
            achievementButton(nil) {
                VStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Text("Achievements").font(.system(size: 15, weight: .semibold))
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.dim)
                        Spacer()
                        Text("\(details.achieved) of \(details.achievements)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.dim)
                    }
                    ProgressView(value: Double(details.achieved), total: Double(details.achievements)).tint(.white)
                }
            }
            ForEach(details.highlights.prefix(4)) { item in
                achievementButton("\(game.id) \(item.id)") {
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
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxWidth: 640, alignment: .leading)
    }

    private func achievementButton(_ id: String?, @ViewBuilder _ label: () -> some View) -> some View {
        let label = label()
        return Button { model.open(.achievements(game: game.id, name: game.name, at: id)) } label: { label.contentShape(Rectangle()) }
            .buttonStyle(.plain).help("See every achievement")
    }

    private func joined(_ names: [String]) -> String? { names.isEmpty ? nil : names.joined(separator: ", ") }
}

/// The buy button of a game on sale: the discount on a green end, the rest in the game's color.
private struct SaleBuyButton: ButtonStyle {
    let accent: GameAccent
    let discount: Int

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 0) {
            Text("−\(discount)%")
                .font(.system(size: 13, weight: .bold)).foregroundStyle(Color(red: 0.04, green: 0.15, blue: 0.08))
                .padding(.leading, 16).padding(.trailing, 11).padding(.vertical, 9)
                .background(Theme.live)
            configuration.label
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(accent.text)
                .padding(.leading, 13).padding(.trailing, 18).padding(.vertical, 9)
                .background(accent.fill)
        }
        .fixedSize()
        .clipShape(Capsule())
        .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
