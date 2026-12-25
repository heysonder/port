import SwiftUI

/// Home before there is a game: sign in to Steam, then pick the first one.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var hasSignedIn = Steam.hasSignedIn
    private enum SignIn { case no, opening, waiting }
    /// How far signing in has got, when it was started from here.
    @State private var signIn = SignIn.no
    @State private var asked: Date?
    @State private var missed = 0
    /// When signing in was first seen, for how long to wait on the library before saying there's nothing in it.
    @State private var signedInAt: Date?
    @State private var now = Date()
    /// For checking what the button does without clicking it.
    @MainActor static var startsSignIn = false

    private var owned: [OwnedGame] { model.ownedGames }

    /// Signed in, and Steam still fetching the library: for up to a minute and a half, as long as nothing has come.
    private var isLoadingLibrary: Bool {
        hasSignedIn && owned.isEmpty && now.timeIntervalSince(signedInAt ?? now) < 90
    }

    var body: some View {
        Group {
            if hasSignedIn || !model.stores.connected.isEmpty, !owned.isEmpty { pick } else { start }
        }
        .overlay(alignment: .bottomLeading) { SetupNotes().padding(.leading, 56).padding(.bottom, 40) }
        .navigationTitle("Home")
        .task {
            if Self.startsSignIn, !hasSignedIn { beginSignIn() }
            while !Task.isCancelled {   // Steam writes both down when it gets to it
                if !hasSignedIn, Steam.hasSignedIn {
                    hasSignedIn = true
                    signedInAt = signedInAt ?? Date()
                    if asked != nil { model.didSignIn() }
                    signIn = .no
                }
                if signIn != .no { await followSignIn() }
                if hasSignedIn { signedInAt = signedInAt ?? Date() }
                now = Date()
                if hasSignedIn, owned.isEmpty { await model.loadDiscover() }
                try? await Task.sleep(for: .seconds(hasSignedIn ? 4 : 1))
            }
        }
    }

    private var start: some View {
        Opening(title: isLoadingLibrary ? "You're in." : hasSignedIn ? "You're in.\nFind a game." : "Sign in,\nand play.",
                detail: isLoadingLibrary ? "Steam is sending your library over. Your games show up here when it's done."
                    : hasSignedIn ? "There are no games in your Steam library yet. Find one to install." : "Use your Steam account. Port never sees your password.") {
            if isLoadingLibrary {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Getting your Steam library…").font(.system(size: 13)).foregroundStyle(Theme.dim)
                }
                .padding(.vertical, 8)
            } else if hasSignedIn {
                Button("Discover Games") { model.isDiscovering = true }.buttonStyle(SolidButton())
            } else {
                Button {
                    if signIn == .no {
                        beginSignIn()
                    } else if let asked, Date().timeIntervalSince(asked) > 1 {   // not for a double click
                        signIn = .no
                        model.stop()
                    }
                } label: {   // the same button as Play: it turns into what is happening, and stops it
                    BusyLabel(text: signIn == .no ? "Sign In to Steam" : signIn == .opening ? "Opening Steam" : "Waiting for Sign-In",
                              isBusy: signIn != .no, stops: signIn != .no, color: GameAccent.plain.text)
                }
                .buttonStyle(SolidButton())
                .animation(.snappy(duration: 0.3), value: signIn)
                .help(signIn == .no ? "" : "Click to cancel")
            }
        }
    }

    private func beginSignIn() {
        (signIn, asked, missed) = (.opening, Date(), 0)
        model.signInToSteam()
    }

    /// Steam's window opening, and closing again without anyone having signed in.
    private func followSignIn() async {
        let isOpen = await Task.detached { Engine.hasWindow(Engine.snapshot().steam) }.value
        guard signIn != .no else { return }   // cancelled while looking
        missed = isOpen ? 0 : missed + 1
        if isOpen { signIn = .waiting }
        else if signIn == .waiting ? missed > 5 : Date().timeIntervalSince(asked ?? .now) > 120 { signIn = .no }
    }

    private var pick: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Pick your first game").font(.system(size: 30, weight: .semibold))
                        Text(model.stores.connected.isEmpty ? "From your Steam library. Click one to install it." : "From your libraries. Click one to install it.").font(.system(size: 13)).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    Button("Discover More") { model.isDiscovering = true }.buttonStyle(QuietButton(large: true))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 170), spacing: 16)], alignment: .leading, spacing: 22) {
                    ForEach(owned) { game in
                        ArtCard(name: game.name, ratio: 2 / 3) {
                            model.isDiscovering = true
                            model.preview(game)
                        } art: {
                            Picture(url: game.poster, side: 480, blur: 20) { ArtName(name: game.name) }.storeTag(game.id, game.name)
                        } caption: {
                            Text(game.sizeLabel ?? " ").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Theme.dim)
                        }
                    }
                }
            }
            .padding(.horizontal, 32).padding(.top, 24).padding(.bottom, 64)
        }
    }
}

/// In the middle of the window, or scrolling in one too short for it.
private struct CenteredOrScrolling: ViewModifier {
    func body(content: Content) -> some View {
        GeometryReader { space in
            ScrollView { content.frame(minHeight: space.size.height) }.scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// A few large words over the wall of covers, and what to do about them.
struct Opening<Actions: View>: View {
    let title: String
    let detail: String
    /// Turns the covers down, when there is something to watch instead.
    var isQuiet = false
    /// Stands in for the covers, for a screen with a picture of its own.
    var backdrop: AnyView?
    /// A small label over the title.
    var tag: AnyView?
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 8) {
                if let tag { tag.padding(.bottom, 6) }
                Text(title).font(.system(size: 30, weight: .semibold)).lineSpacing(1)
                Text(detail).font(.system(size: 13)).foregroundStyle(Theme.dim)
            }
            actions
        }
        .frame(width: 440, alignment: .leading)
        .padding(.leading, 56).padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(CenteredOrScrolling())
        .background {
            if let backdrop { backdrop.ignoresSafeArea(edges: [.top, .bottom, .trailing]) }
            else { ArtWall().opacity(isQuiet ? 0.3 : 0.9).animation(.easeInOut(duration: 1.2), value: isQuiet).ignoresSafeArea(edges: [.top, .bottom, .trailing]) }
        }
        .toolbarBackground(.hidden, for: .windowToolbar)   // the covers go all the way up
    }
}
