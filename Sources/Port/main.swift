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
    MainActor.assumeIsolated { Snapshot.render(to: arguments[index + 1], demo: arguments.contains("--demo")) }
    exit(0)
}
if arguments.contains("--setup") {
    exit(MainActor.assumeIsolated { SetupRehearsal.run() })
}
PortApp.main()
