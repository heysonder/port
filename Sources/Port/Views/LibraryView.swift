import SwiftUI

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var deleting: Game?

    private let columns = [GridItem(.adaptive(minimum: 164, maximum: 220), spacing: 20)]

    var body: some View {
        if model.games.isEmpty {
            VStack(spacing: 14) {
                Text("Nothing installed yet")
                    .font(.system(size: 22, weight: .semibold))
                Text("Sign in to Steam and install a game.\nIt shows up here when it's ready.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                Button("Open Steam") { model.openSteam() }
                    .buttonStyle(SolidButton())
                    .padding(.top, 6)
            }
        } else {
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 26) {
                    ForEach(model.games) { game in
                        GameCard(game: game, state: model.states[game.id],
                                 play: { model.play(game) }, quit: { model.quit(game) })
                            .contextMenu {
                                if model.states[game.id] != nil {
                                    Button("Quit Game") { model.quit(game) }
                                } else {
                                    Button("Play") { model.play(game) }.disabled(!game.isInstalled)
                                }
                                Divider()
                                Button("Show in Finder") { model.reveal(game.folder) }
                                Button("Delete…", role: .destructive) { deleting = game }
                            }
                    }
                }
                .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 28)
            }
            .confirmationDialog("Delete \(deleting?.name ?? "this game")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                presenting: deleting) { game in
                Button("Delete", role: .destructive) { model.delete(game) }
                Button("Cancel", role: .cancel) {}
            } message: { game in
                Text("This removes its \(game.sizeLabel) of files from this Mac. You can install it again from Steam.")
            }
        }
    }
}

struct GameCard: View {
    let game: Game
    let state: AppModel.GameState?
    let play: () -> Void
    let quit: () -> Void
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button(action: play) {
                Color.clear
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .overlay { Poster(game: game) }
                    .overlay { overlay }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(isHovering ? 0.28 : 0.08), lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .disabled(!game.isInstalled)
            .overlay(alignment: .bottom) {
                // A way out that doesn't depend on the game responding.
                if isHovering, state != nil {
                    Button("Quit Game", action: quit)
                        .buttonStyle(QuietButton())
                        .padding(10)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(game.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(caption)
                    .font(Theme.mono(10.5))
                    .foregroundStyle(Theme.dim)
            }
        }
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }

    private var caption: String {
        if game.isInstalled, game.isUpdating { return "Update in progress" }
        if let fraction = game.downloadFraction { return "Downloading \(Int(fraction * 100))%" }
        return game.isInstalled ? game.sizeLabel : "Queued"
    }

    @ViewBuilder private var overlay: some View {
        if case .starting(let message) = state {
            ZStack {
                Color.black.opacity(0.62)
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(message).font(.system(size: 12, weight: .medium))
                }
            }
        } else if state == .playing {
            ZStack(alignment: .topLeading) {
                Color.black.opacity(isHovering ? 0.35 : 0)
                HStack(spacing: 5) {
                    Circle().fill(Theme.live).frame(width: 6, height: 6)
                    Text("Playing").font(.system(size: 11, weight: .semibold))
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.black.opacity(0.7), in: Capsule())
                .padding(8)
            }
        } else if !game.isInstalled {
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.6)
                if let fraction = game.downloadFraction {
                    GeometryReader { geometry in
                        Color.white.frame(width: geometry.size.width * fraction)
                    }
                    .frame(height: 3)
                }
            }
        } else if isHovering {
            ZStack {
                Color.black.opacity(0.35)
                Image(systemName: "play.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.black)
                    .offset(x: 1.5)
                    .frame(width: 50, height: 50)
                    .background(.white, in: Circle())
            }
        }
    }
}

/// A game's poster, with its name as a stand-in until the art arrives.
struct Poster: View {
    let game: Game
    @State private var image: NSImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.03)], startPoint: .top, endPoint: .bottom)
                Text(game.name)
                    .font(Theme.mono(13, .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(4)
                    .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: game.id) {
            if let data = await Artwork.load(for: game.id) { image = NSImage(data: data) }
        }
    }
}
