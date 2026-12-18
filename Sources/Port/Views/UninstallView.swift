import SwiftUI

/// Taking Port off the Mac: a choice, one progress bar, and a goodbye. The same shape as first-run setup.
struct UninstallView: View {
    @Environment(AppModel.self) private var model
    let flow: UninstallFlow

    var body: some View {
        Group {
            switch flow.phase {
            case .choosing: choosing
            case .running: running
            case .done: done
            }
        }
        .transition(.opacity)
    }

    private var choosing: some View {
        Opening(title: "Uninstall Port.", detail: "Everything Port put on this Mac goes with it.", backdrop: AnyView(farewell)) {
            VStack(spacing: 10) {
                choice(keeps: true, symbol: "externaldrive", title: "Keep my games and saves",
                       detail: "Steam, your games and what they saved stay on this Mac, ready if Port comes back.")
                choice(keeps: false, symbol: "trash", title: "Remove everything",
                       detail: "Also deletes Steam, every installed game and what the games saved on this Mac.")
            }
            HStack(spacing: 8) {
                Image(systemName: "internaldrive").foregroundStyle(Theme.dim)
                Text(frees).foregroundStyle(Theme.dim)
            }
            .font(.system(size: 12.5))
            HStack(spacing: 10) {
                Button("Uninstall") { withAnimation(.easeOut(duration: 0.3)) { flow.start() } }.buttonStyle(SolidButton())
                Button("Cancel") { withAnimation(.easeOut(duration: 0.3)) { model.uninstall = nil } }.buttonStyle(QuietButton(large: true))
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    /// Port's own icon, leaving as the uninstall goes: smaller and fainter, then not there.
    private var farewell: some View {
        let left = flow.phase == .choosing ? 1 : flow.phase == .running ? 1 - flow.fraction : 0
        return GeometryReader { space in
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high)
                .frame(width: 300, height: 300)
                .opacity(0.5 * left)
                .scaleEffect(0.86 + 0.14 * left)
                .position(x: max(space.size.width - 260, 760), y: space.size.height / 2)
                .animation(.easeInOut(duration: 0.6), value: left)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var frees: String {
        guard let rest = flow.restSize, flow.keepsGames || flow.gamesSize != nil else { return "Measuring what this frees…" }
        return "Frees \(label(rest + (flow.keepsGames ? 0 : flow.gamesSize ?? 0))) on this Mac. This can't be undone."
    }

    private func choice(keeps: Bool, symbol: String, title: String, detail: String) -> some View {
        let isChosen = flow.keepsGames == keeps
        return Button { flow.keepsGames = keeps } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol).font(.system(size: 17)).frame(width: 24).foregroundStyle(.white.opacity(isChosen ? 1 : 0.55))
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(title).font(.system(size: 13.5, weight: .semibold))
                        Spacer(minLength: 8)
                        if let size = keeps ? nil : flow.gamesSize { Text(label(size)).font(.system(size: 12.5)).foregroundStyle(Theme.dim) }
                    }
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(isChosen ? 0.08 : 0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(isChosen ? 0.95 : 0.12), lineWidth: isChosen ? 2 : 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var running: some View {
        Opening(title: "Uninstalling\nPort.", detail: "This takes a moment. Port quits when it's done.", backdrop: AnyView(farewell)) {
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.raised)
                        Capsule().fill(.white).frame(width: max(4, geometry.size.width * flow.fraction))
                    }
                }
                .frame(height: 4)
                .animation(.linear(duration: 0.25), value: flow.fraction)
                HStack {
                    Text(flow.step)
                    Spacer()
                    Text("\(Int(flow.fraction * 100))%").font(Theme.mono(12))
                }
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.dim)
            }
        }
    }

    private var done: some View {
        Opening(title: "Port is off\nyour Mac.", detail: goodbye, backdrop: AnyView(farewell)) {
            if !flow.left.isEmpty {
                Text("Couldn't delete: \(flow.left.map(\.lastPathComponent).joined(separator: ", "))")
                    .font(.system(size: 12.5)).foregroundStyle(Color.red.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button("Quit Port") { flow.finish() }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction)
                if flow.keepsGames {
                    Button("Show My Games in Finder") { model.reveal(Paths.cellar) }.buttonStyle(QuietButton(large: true))
                }
            }
        }
    }

    private var goodbye: String {
        let freed = flow.freed > 0 ? "\(label(flow.freed)) freed. " : ""
        return freed + (flow.keepsGames ? "Your games and saves are still here. Thanks for playing." : "Nothing of it is left. Thanks for playing.")
    }

    private func label(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}
