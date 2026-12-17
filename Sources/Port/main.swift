import SwiftUI

struct PortApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Port", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 860, minHeight: 560)
                .preferredColorScheme(.dark)
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { model.isShowingSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
                    .disabled(model.needsSetup)
            }
        }
        .defaultSize(width: 1040, height: 680)
    }
}

// Developer entry points; a normal launch falls through to the app.
let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
    let game = arguments.firstIndex(of: "--game").flatMap { $0 + 1 < arguments.count ? Int(arguments[$0 + 1]) : nil }
    MainActor.assumeIsolated { Snapshot.render(to: arguments[index + 1], demo: arguments.contains("--demo"), install: arguments.contains("--install"),
                    preview: arguments.firstIndex(of: "--preview").flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil }, game: game, more: arguments.contains("--more")) }
    exit(0)
}
if arguments.contains("--setup") {
    exit(MainActor.assumeIsolated { SetupRehearsal.run() })
}
PortApp.main()
