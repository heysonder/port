import SwiftUI

/// A newer Port: what's in it, and a button that installs it.
struct UpdatePanel: View {
    @Environment(AppModel.self) private var model
    let update: Update

    private var updater: Updater { model.updater }

    /// Nothing is being downloaded or installed yet.
    private var isChoosing: Bool {
        switch updater.stage {
        case .idle, .failed: true
        case .downloading, .installing: false
        }
    }

    var body: some View {
        PanelFrame(height: 420, close: isChoosing ? "Not Now" : "Hide", main: isChoosing ? AnyView(install) : nil) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 16) {
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Port \(update.version) is out").font(.system(size: 22, weight: .bold))
                            Text("You have \(Updater.current). The download is \(ByteCountFormatter.string(fromByteCount: update.size, countStyle: .file)).")
                                .font(.system(size: 12.5)).foregroundStyle(Theme.dim)
                        }
                    }
                    if case .failed(let problem) = updater.stage {
                        Label(problem, systemImage: "exclamationmark.triangle.fill").font(.system(size: 13)).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(Array(update.notes.components(separatedBy: .newlines).enumerated()), id: \.offset) { line($0.element) }
                }
                .textSelection(.enabled).tint(.white)
                .frame(maxWidth: .infinity, alignment: .leading).padding(28)
            }
        } buttons: {
            switch updater.stage {
            case .downloading(let fraction):
                ProgressView(value: fraction).tint(.white).frame(width: 160)
                Text("Downloading \(Int(fraction * 100))%").font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.dim)
            case .installing:
                ProgressView().controlSize(.small)
                Text("Installing…").font(.system(size: 12)).foregroundStyle(Theme.dim)
            case .idle, .failed:
                Button("Open on GitHub") { NSWorkspace.shared.open(update.page) }.buttonStyle(QuietButton(large: true))
            }
        }
    }

    private var install: some View {
        Button("Update and Reopen") { Task { await updater.install(update) } }.buttonStyle(SolidButton())
            .disabled(!model.states.isEmpty)
            .help(model.states.isEmpty ? "Port closes and opens again by itself" : "Quit your game first")
    }

    /// Release notes are written in Markdown; headings and lists are the parts that need laying out.
    @ViewBuilder private func line(_ text: String) -> some View {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#") {
            words(String(trimmed.drop { $0 == "#" || $0 == " " })).font(.system(size: 15, weight: .semibold))
        } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•").foregroundStyle(Theme.dim); words(String(trimmed.dropFirst(2))) }
                .font(.system(size: 13.5))
        } else if !trimmed.isEmpty { words(trimmed).font(.system(size: 13.5)) }
    }

    private func words(_ text: String) -> some View {
        Text((try? AttributedString(markdown: text)) ?? AttributedString(text)).foregroundStyle(.white.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
    }
}
