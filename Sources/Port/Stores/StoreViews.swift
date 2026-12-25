import SwiftUI

/// Which store a game is from, small, on its cover, or that it can't run. Only once there is a store besides Steam:
/// until then there is nothing to tell apart.
private struct StoreTagged: ViewModifier {
    @Environment(AppModel.self) private var model
    let id: Int
    let name: String
    let isHidden: Bool

    func body(content: Content) -> some View {
        if model.stores.connected.isEmpty {
            content
        } else {
            let cantRun = Stores.shelf(for: id)?.cantRun(name) == true
            content
                .opacity(cantRun ? 0.45 : 1)
                .overlay(alignment: .topLeading) {
                    if !isHidden {
                        Text(cantRun ? "Can't run" : StoreKind(of: id).title)
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(.black.opacity(0.7), in: Capsule())
                            .padding(8)
                    }
                }
        }
    }
}

extension View {
    /// - Parameter hidden: something else is in the corner.
    func storeTag(_ id: Int, _ name: String, hidden: Bool = false) -> some View { modifier(StoreTagged(id: id, name: name, isHidden: hidden)) }
}

/// All the games, or one store's.
struct StoreChips: View {
    let kinds: [StoreKind]
    @Binding var chosen: StoreKind?

    var body: some View {
        HStack(spacing: 6) {
            chip("All", nil)
            ForEach(kinds, id: \.self) { chip($0.title, $0) }
        }
    }

    private func chip(_ title: String, _ kind: StoreKind?) -> some View {
        Button { chosen = kind } label: {
            Text(title).font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(chosen == kind ? Color.white : Theme.dim)
                .padding(.horizontal, 11).padding(.vertical, 4)
                .background(chosen == kind ? Color.white.opacity(0.16) : Theme.raised, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen == kind ? .isSelected : [])
    }
}

/// In place of Play while a game from another store downloads, which Port can pause: Steam's are paused in Steam.
struct StoreDownload: View {
    @Environment(AppModel.self) private var model
    let game: Game
    let accent: GameAccent

    private var line: String {
        guard let fraction = game.downloadFraction else { return game.isPaused ? "Paused" : "Waiting to download" }
        let size = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        return "\(game.isPaused ? "Paused at" : "Downloading") \(Int(fraction * 100))% · \(size(game.bytesDownloaded)) of \(size(game.bytesToDownload))"
    }

    var body: some View {
        let store = model.stores.store(of: game.id)
        if store?.program == nil {   // a launcher's downloads are paused in its own window
            Button(game.isPaused ? "Resume" : "Pause") {
                store?.setPaused(!game.isPaused, game.id)
                Task { await model.refresh() }
            }
            .buttonStyle(QuietButton(large: true))
        }
        VStack(alignment: .leading, spacing: 6) {
            Text(line).font(.system(size: 13)).monospacedDigit().lineLimit(1)
            Capsule().fill(Theme.raised).frame(height: 5)
                .overlay(alignment: .leading) {
                    GeometryReader { space in Capsule().fill(accent.fill).frame(width: space.size.width * (game.downloadFraction ?? 0)) }
                }
                .clipShape(Capsule())
        }
        .frame(maxWidth: 280, alignment: .leading)
        .padding(.leading, 4)
    }
}

/// On the Discover page, for a store whose games are found and installed in its own window.
struct LauncherRow: View {
    @Environment(AppModel.self) private var model
    let store: any GameStore

    var body: some View {
        HStack(spacing: 14) {
            Text("\(store.kind.title)'s games are installed in its own window, and show up in your library once they are.").font(.system(size: 13)).foregroundStyle(Theme.dim)
            Button("Open \(store.kind.title)") { model.openLauncher(of: store) }.buttonStyle(QuietButton())
        }
    }
}

/// The Accounts page of Settings.
struct AccountSettings: View {
    @Environment(AppModel.self) private var model
    @State private var hasSignedIn = Steam.hasSignedIn

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if hasSignedIn {
                        // Steam only signs out from its own menu.
                        Button("Open Steam") { model.openSteam() }.help("Sign out from Steam's own menu")
                    } else {
                        Button("Sign In") { model.signInToSteam() }
                    }
                } label: {
                    Text("Steam")
                    Text(hasSignedIn ? "Signed in" : "Not signed in")
                }
                .disabled(model.needsSetup)
                ForEach(StoreKind.allCases.filter { $0 != .steam }, id: \.self) { StoreAccount(kind: $0) }
            } footer: {
                Text("You sign in on each store's own page. Port never sees your passwords.")
            }
        }
        .onAppear { hasSignedIn = Steam.hasSignedIn }
    }
}

private struct StoreAccount: View {
    @Environment(AppModel.self) private var model
    let kind: StoreKind
    /// The store whose sign-in page is open. Until someone has signed in, it is only here.
    @State private var signingIn: (any GameStore)?
    @State private var isDisconnecting = false
    @State private var asks = false

    private var store: (any GameStore)? { model.stores.store(kind) }

    private var status: String {
        guard let store else { return kind.detail }
        if let status = store.status { return status }
        guard let account = store.account else { return "Signed out" }
        return store.isLoading ? "Getting your library…" : "Signed in as \(account)"
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                if let store {
                    if store.account == nil { Button(store.program == nil ? "Sign In" : "Set Up") { signingIn = store } }
                    else if store.program != nil { Button("Open") { model.openLauncher(of: store) } }
                    Button("Disconnect") { asks = true }
                        .disabled(isDisconnecting || model.states.keys.contains { StoreKind(of: $0) == kind })   // not while a game of its is open
                } else {
                    Button("Connect") { signingIn = model.stores.make(kind) }.disabled(model.needsSetup || isDisconnecting)
                }
            }
            .fixedSize()
        } label: {
            Text(kind.title)
            Text(status)
        }
        .sheet(isPresented: Binding(get: { signingIn != nil }, set: { if !$0 { close() } })) {
            if let signingIn { StoreSignIn(store: signingIn, done: { finish(signingIn) }, cancel: close) }
        }
        .confirmationDialog("Disconnect \(kind.title)?", isPresented: $asks) {
            Button("Disconnect", role: .destructive) {
                guard let store else { return }
                isDisconnecting = true
                Task { await model.disconnect(store); isDisconnecting = false }
            }
        } message: {
            if store?.program != nil {
                Text("\(kind.title) closes and its games leave Port. Both stay on this Mac, still signed in, for when you connect again. To free their space or sign out, use \(kind.title)'s own window first.")
            } else { Text("Its games leave Port, and downloads are called off. Installed games stay on this Mac for when you connect again. To free their space, uninstall them first.") }
        }
    }

    private func finish(_ store: any GameStore) {
        signingIn = nil
        model.stores.connect(store)
        Task { await store.load(); await model.refresh() }
    }

    /// Closed without signing in: whatever was fetched for it goes again.
    private func close() {
        guard let store = signingIn else { return }
        signingIn = nil
        guard self.store == nil else { return }
        isDisconnecting = true
        Task { await store.disconnect(); isDisconnecting = false }
    }
}

private struct StoreSignIn: View {
    let store: any GameStore
    let done: () -> Void
    let cancel: () -> Void
    @State private var isExplaining = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Sign in to \(store.kind.title)").font(.system(size: 15, weight: .semibold))
                Text(store.program == nil ? "This is the store's own page." : "\(store.kind.title) opens in a window of its own.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(18)
            store.signInView(done: done).frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Text("Port never sees your password.").font(.system(size: 11.5)).foregroundStyle(.secondary)
                Button { isExplaining.toggle() } label: { Image(systemName: "info.circle").font(.system(size: 12)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("How this works").accessibilityLabel("How this works")
                    .popover(isPresented: $isExplaining, arrowEdge: .top) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("How this works").font(.system(size: 13, weight: .semibold))
                            Text(store.program == nil
                                 ? "The page above comes straight from \(store.kind.title)'s website, and you type into it, not into Port. Once you have signed in, \(store.kind.title) gives Port a sign-in token in place of your password, and that is all Port keeps."
                                 : "\(store.kind.title) shows its own window, and you type into that, not into Port. It keeps you signed in itself. Port only checks its log to see when you have signed in, and keeps nothing from it.")
                            Text("Port's code is public, so anyone can check this.").foregroundStyle(.secondary)
                        }
                        .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true).frame(width: 300, alignment: .leading).padding(14)
                    }
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
            }
            .padding(16)
        }
        .frame(width: 540, height: store.program == nil ? 700 : 300)
    }
}
