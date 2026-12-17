import SwiftUI

/// A picture with a name and a line under it, which opens something.
struct ArtCard<Art: View, Caption: View>: View {
    let name: String
    let ratio: CGFloat
    let open: () -> Void
    @ViewBuilder let art: Art
    @ViewBuilder let caption: Caption
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .aspectRatio(ratio, contentMode: .fit)
                    .overlay { art }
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

extension ArtCard where Art == Picture<ArtName> {
    /// One whose picture is at an address, made no larger than `side`.
    init(name: String, art: URL?, ratio: CGFloat, side: Int, open: @escaping () -> Void, @ViewBuilder caption: () -> Caption) {
        self.init(name: name, ratio: ratio, open: open, art: { Picture(url: art, side: side, blur: 20) { ArtName(name: name) } }, caption: caption)
    }
}

/// Stands in for a picture that can't be found.
struct ArtName: View {
    let name: String

    var body: some View {
        Theme.raised.overlay {
            Text(name).font(Theme.mono(11, .semibold)).foregroundStyle(Theme.dim).multilineTextAlignment(.center).padding(8)
        }
    }
}

/// A game from the store: its price, or that you have it, and what people think of it.
struct StoreCard: View {
    @Environment(AppModel.self) private var model
    let game: StoreGame
    let open: () -> Void

    var body: some View {
        ArtCard(name: game.name, art: game.capsule, ratio: 616 / 353, side: 860, open: open) {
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
}
