import SwiftUI

/// The bottom left corner while Port is being set up and signed in: how Port works, a line at a time, and, for as long
/// as macOS has a question on screen, what the question is about.
struct SetupNotes: View {
    var showsTips = false
    /// What the tips are about, and the tips: Port's own unless told otherwise.
    var heading = "How Port works"
    var tips = Self.portTips
    @State private var isAsking = false
    @State private var tip = 0

    static let portTips = [
        ("play.fill", "Press Play and Steam starts quietly in the background."),
        ("macwindow", "Port runs the Windows version of Steam, so games that never came to the Mac show up too."),
        ("cpu", "Windows graphics are translated to Metal, your Mac's own, while you play."),
        ("gauge.with.needle", "After you play, a game gets a rating for how well it ran on your Mac."),
        ("trophy.fill", "Every game has its own page, with your time, achievements and news."),
        ("hourglass", "A game's first start is often its slowest, while it gets its graphics ready for your Mac."),
        ("archivebox.fill", "Steam and your games live in one folder, called the cellar."),
    ]

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if isAsking { question.transition(.opacity.combined(with: .move(edge: .bottom))) }
            else if showsTips { tipLine(tips[tip % tips.count]).id(tip).transition(.opacity) }
        }
        .frame(width: 440, alignment: .bottomLeading)
        .animation(.easeInOut(duration: 0.4), value: isAsking)
        .animation(.easeInOut(duration: 0.6), value: tip)
        .allowsHitTesting(false)
        .task {
            var last = Date.distantPast
            while !Task.isCancelled {
                let now = await Task.detached { Self.macIsAsking }.value
                if now { last = Date() }
                isAsking = now || Date().timeIntervalSince(last) < 1   // one question often follows another
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(7))
                if !isAsking { tip = (tip + 1) % tips.count }
            }
        }
    }

    /// Permission and firewall questions are all windows of this one program. What they say can't be read from here.
    private nonisolated static var macIsAsking: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { $0[kCGWindowOwnerName as String] as? String == "UserNotificationCenter" }
    }

    private func tipLine(_ tip: (String, String)) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(heading).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.4))
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: tip.0).font(.system(size: 12)).frame(width: 16)
                Text(tip.1).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white.opacity(0.75))
        }
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What your Mac is asking").font(.system(size: 13, weight: .semibold))
            line("mic.fill", "Microphone", "for voice chat.")
            line("network", "Local network", "to find your other devices.")
            line("shield.fill", "\u{201C}wine\u{201D} or \u{201C}wineserver\u{201D}", "the parts of Port that run Steam. Allow these.")
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.1)) }
        .accessibilityElement(children: .combine)
    }

    private func line(_ symbol: String, _ name: String, _ reason: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75)).frame(width: 16)
            Text("\(Text(name).foregroundStyle(.white)): \(reason)").foregroundStyle(Theme.dim)
        }
        .font(.system(size: 12.5))
    }
}
