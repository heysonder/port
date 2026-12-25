import SwiftUI

/// The friends who are online, and what each is playing.
struct FriendsCard: View {
    @Environment(AppModel.self) private var model
    let friends: Friends.List
    @State private var pointedAt: UInt64?

    private var rest: String? {
        guard friends.offline > 0 else { return nil }
        return friends.online.isEmpty ? "\(friends.offline) offline" : "and \(friends.offline) offline"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if friends.isSignedOut {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Steam was signed out").font(.system(size: 13, weight: .medium))
                        Text("Your account signed in somewhere else, such as Steam for Mac. Steam signs in again when it restarts.")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if model.isSigningInAgain {
                        ProgressView().controlSize(.small)
                    } else if model.states.isEmpty {   // restarting Steam would close a game
                        Button("Sign In Again") { model.signInAgain() }.buttonStyle(QuietButton())
                    }
                }
            } else if friends.online.isEmpty {
                Text("Nobody is online right now").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 20, alignment: .leading)], alignment: .leading, spacing: 14) {
                    ForEach(friends.online) { friend in row(friend) }
                }
            }
            if let rest { Text(rest).font(.system(size: 11.5)).foregroundStyle(Theme.dim) }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// The game a friend is in, when it is one of yours.
    private func page(_ friend: Friend) -> Game? { friend.game.flatMap { id in model.games.first { $0.id == id } } }

    private func row(_ friend: Friend) -> some View {
        let game = page(friend)
        return Button { model.open(.friend(friend)) } label: {
            HStack(spacing: 12) {
                Picture(url: friend.avatar, side: 128, blur: 8) {
                    Image(systemName: "person.fill").font(.system(size: 16)).foregroundStyle(Theme.faint)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.raised)
                }
                .frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(friend.name).font(.system(size: 13, weight: .medium))
                    HStack(spacing: 5) {
                        if friend.isPlaying { Circle().fill(Theme.live).frame(width: 6, height: 6) }
                        Text(friend.line).font(.system(size: 11.5)).foregroundStyle(friend.isPlaying ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(Theme.dim))
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(pointedAt == friend.id ? Color.white.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-6)   // the highlight reaches past the row without moving it
        .onHover { pointedAt = $0 ? friend.id : pointedAt == friend.id ? nil : pointedAt }
        .help("\(friend.name): \(friend.line)")
        .contextMenu {
            Button("Chat in Steam") { model.chat(with: friend.id) }
            if let game { Button("\(game.name)'s Page") { model.viewing = game.id } }
            if let profile = friend.profile { Button("Steam Profile") { NSWorkspace.shared.open(profile) } }
        }
    }
}
