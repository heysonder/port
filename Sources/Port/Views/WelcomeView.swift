import SwiftUI

/// Home before there is a game: sign in to Steam, then pick the first one.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var hasSignedIn = Steam.hasSignedIn
    /// Signing in was started from here.
    @State private var asked = false
    /// Steam was asked for and its window takes a moment.
    @State private var isOpening = false

    private var owned: [OwnedGame] { model.catalog?.games ?? [] }

    var body: some View {
        Group {
            if hasSignedIn, !owned.isEmpty { pick } else { start }
        }
        .navigationTitle("Home")
        .task {
            while !Task.isCancelled {   // Steam writes both down when it gets to it
                if !hasSignedIn, Steam.hasSignedIn {
                    hasSignedIn = true
                    if asked { model.didSignIn() }
                }
                if hasSignedIn, owned.isEmpty { await model.loadDiscover() }
                try? await Task.sleep(for: .seconds(hasSignedIn ? 4 : 1))
            }
        }
    }

    private var start: some View {
        Opening(title: hasSignedIn ? "You're in.\nFind a game." : "Sign in,\nand play.",
                detail: hasSignedIn ? "Getting your Steam library. It shows up here in a moment." : "Use your Steam account. Port never sees your password.") {
            if hasSignedIn {
                Button("Discover Games") { model.isDiscovering = true }.buttonStyle(SolidButton())
            } else {
                HStack(spacing: 14) {
                    Button("Sign In to Steam") {
                        model.signInToSteam()
                        (asked, isOpening) = (true, true)
                        Task { try? await Task.sleep(for: .seconds(25)); isOpening = false }
                    }
                    .buttonStyle(SolidButton()).disabled(isOpening)
                    if isOpening {
                        ProgressView().controlSize(.small)
                        Text("Opening Steam's sign-in…").font(.system(size: 12.5)).foregroundStyle(Theme.dim)
                    }
                }
            }
        }
    }

    private var pick: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Pick your first game").font(.system(size: 30, weight: .semibold))
                        Text("From your Steam library. Click one to install it.").font(.system(size: 13)).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    Button("Discover More") { model.isDiscovering = true }.buttonStyle(QuietButton(large: true))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 170), spacing: 16)], alignment: .leading, spacing: 22) {
                    ForEach(owned) { game in
                        ArtCard(name: game.name, art: game.poster, ratio: 2 / 3, side: 480) {
                            model.isDiscovering = true
                            model.preview(game)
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
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: 30, weight: .semibold)).lineSpacing(1)
                Text(detail).font(.system(size: 13)).foregroundStyle(Theme.dim)
            }
            actions
        }
        .frame(width: 440, alignment: .leading)
        .padding(.leading, 56).padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(CenteredOrScrolling())
        .background { ArtWall().opacity(isQuiet ? 0.3 : 0.9).animation(.easeInOut(duration: 1.2), value: isQuiet).ignoresSafeArea() }
        .toolbarBackground(.hidden, for: .windowToolbar)   // the covers go all the way up
    }
}
