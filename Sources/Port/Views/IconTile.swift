import SwiftUI

/// One of Port's icons, small. The bright edge its glass has in the Dock turns into a jagged line at this size, so
/// the tile is cut just inside it, and the picture is made at the size it is shown.
struct IconTile: View {
    let icon: AppIcon
    let side: CGFloat
    var isChosen = false

    @MainActor private static var made: [String: CGImage] = [:]

    private var picture: CGImage? {
        let key = "\(icon.rawValue) \(side)"
        if let known = Self.made[key] { return known }
        let image = Bundle.main.url(forResource: "icon-\(icon.rawValue)", withExtension: "png").flatMap { try? Data(contentsOf: $0) }
            .flatMap { PictureStore.decode($0, side: Int(side * 1.08 * 2)) }
        Self.made[key] = image
        return image
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.235, style: .continuous)
        Group {
            if let picture {
                Image(decorative: picture, scale: 2).resizable().interpolation(.high).frame(width: side * 1.08, height: side * 1.08)
            } else { Theme.raised }
        }
        .frame(width: side, height: side).background(Color(white: 0.1)).clipShape(shape)
        .padding(4)
        .overlay { if isChosen { RoundedRectangle(cornerRadius: side * 0.235 + 4, style: .continuous).strokeBorder(.white, lineWidth: 2) } }
    }
}
