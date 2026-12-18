import SwiftUI

/// The wide picture at the top of a page, with the game's title on it. It runs up behind the toolbar as a reflection.
struct GameBanner: View {
    let id: Int
    let name: String
    /// Where to get the picture when Steam hasn't fetched it.
    var remote: URL?
    /// A game that isn't installed, whose title comes from the store too.
    var isOffer = false
    /// A card on a page of other things, as on Home: shorter, rounded, with room around it. The game's own page has
    /// the banner edge to edge, and the two should not be taken for each other.
    var isCard = false
    /// A line under the title, on a card.
    var caption: String?
    /// Told once the picture has been looked for.
    var found: (CGImage?) -> Void = { _ in }

    @State private var banner: CGImage?
    /// How far out of focus the banner is; it sharpens as it arrives.
    @State private var bannerBlur: CGFloat = 0
    @State private var logo: CGImage?
    /// The banner and title have been looked for, so if they are missing there are none.
    @State private var hasLookedForArt = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bannerHeight: CGFloat { isCard ? 210 : 300 }

    var body: some View {
        if isCard { card } else { whole }
    }

    private var card: some View {
        picture
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.2), .init(color: .black.opacity(0.82), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    title
                    if let caption { Text(caption).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)) }
                }
                .padding(22)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .task(id: id) { await loadArt() }
    }

    private var whole: some View {
        picture
            .overlay { reflection.offset(y: -bannerHeight) }
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: Theme.background, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                title.padding(.horizontal, 32).padding(.bottom, 10)
            }
            .task(id: id) { await loadArt() }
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
        let key = "banner \(id)", logoKey = "logo \(id)"
        if let shown = PictureStore.shown(key) {
            (banner, logo, bannerBlur, hasLookedForArt) = (shown, PictureStore.shown(logoKey), 0, true)
            found(shown)
            return
        }
        (banner, logo, hasLookedForArt) = (nil, nil, false)
        async let wide = PictureStore.load(Artwork.banner(for: id) ?? remote, side: 2400)
        async let title = PictureStore.load(Artwork.logo(for: id) ?? (!isOffer ? nil : URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/logo.png")), side: 900)
        let (newBanner, newLogo) = await (wide, title)
        guard !Task.isCancelled else { return }
        if let newBanner { PictureStore.keep(newBanner, for: key) }
        if let newLogo { PictureStore.keep(newLogo, for: logoKey) }
        bannerBlur = reduceMotion ? 0 : 36
        (banner, logo, hasLookedForArt) = (newBanner, newLogo, true)
        found(newBanner)
        guard !reduceMotion else { return }
        try? await Task.sleep(for: .milliseconds(30))
        withAnimation(.easeOut(duration: 0.8)) { bannerBlur = 0 }
    }

    private var picture: some View {
        Color.clear
            .frame(height: bannerHeight)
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
                .frame(maxWidth: isCard ? 240 : 320, maxHeight: isCard ? 70 : 120, alignment: .bottomLeading)
                .shadow(color: .black.opacity(0.5), radius: 12)
                .blur(radius: bannerBlur / 3)
                .accessibilityElement().accessibilityLabel(name)
        } else if hasLookedForArt {
            Text(name).font(.system(size: 32, weight: .bold)).lineLimit(2)
        }
    }
}
