import SwiftUI

/// A game's license agreements, asked for in Port in place of the window Steam would open.
struct AgreementPanel: View {
    @Environment(AppModel.self) private var model
    let game: Int
    let name: String
    let list: [Agreement]

    @State private var icon: CGImage?

    var body: some View {
        PanelFrame(height: 212 + CGFloat(list.count) * 56, close: "Cancel", main: AnyView(agree)) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    Group {
                        if let icon { Image(decorative: icon, scale: 2).resizable().interpolation(.high) } else { Theme.raised }
                    }
                    .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(list.count == 1 ? "\(name) has a license agreement" : "\(name) has license agreements")
                            .font(.system(size: 20, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                        Text("Its publisher asks you to accept before you play. Port passes your answer to Steam.")
                            .font(.system(size: 12.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(spacing: 8) {
                    ForEach(list) { agreement in
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text").font(.system(size: 15)).foregroundStyle(Theme.dim).frame(width: 22)
                            Text(agreement.name).font(.system(size: 13.5)).lineLimit(2)
                            Spacer(minLength: 8)
                            if let page = agreement.page {
                                Button("Read") { NSWorkspace.shared.open(page) }.buttonStyle(QuietButton())
                                    .help("Opens the agreement in your browser").accessibilityLabel("Read \(agreement.name)")
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(28)
        } buttons: {
            EmptyView()
        }
        .task { icon = await Task.detached { [game] in GameShortcuts.icon(for: game, side: 112) }.value }
    }

    private var agree: some View {
        Button("Agree and Play") { model.agree(to: list, for: game) }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction)
    }
}
