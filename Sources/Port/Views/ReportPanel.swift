import SwiftUI

/// Telling Port's maker about a game that didn't work. Everything the report says is on screen, and it is only copied:
/// Port sends nothing.
struct ReportPanel: View {
    @Environment(AppModel.self) private var model
    let game: Game

    @State private var problem: ProblemReport.Problem?
    @State private var note = ""
    @State private var speed: PlayReport?
    @State private var copied: String?
    @State private var icon: CGImage?
    @State private var crash: CrashFiles?
    @State private var isPacking = false

    /// `problem` is what Port already knows went wrong.
    init(game: Game, problem: ProblemReport.Problem? = nil) {
        self.game = game
        _problem = State(initialValue: problem)
    }

    private var report: ProblemReport? {
        problem.map {
            ProblemReport(game: game, problem: $0, note: note, speed: speed,
                          hasMods: model.mods.found[game.id]?.contains(where: \.isOn) ?? false, crash: crash?.summary ?? [])
        }
    }

    var body: some View {
        PanelFrame(height: problem == nil ? 344 : 640, width: 600, close: "Close", main: AnyView(send)) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 13) {
                        if let icon { Image(decorative: icon, scale: 2).resizable().interpolation(.high).frame(width: 44, height: 44) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("What went wrong?").font(.system(size: 20, weight: .bold))
                            Text(game.name).font(.system(size: 13)).foregroundStyle(Theme.dim).lineLimit(1)
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        ForEach(ProblemReport.Problem.allCases, id: \.self) { choice($0) }
                    }
                    if let report { details(report).transition(.opacity) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 26).padding(.top, 26).padding(.bottom, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
        } buttons: {
            if let report, let crash, [.start, .closed, .frozen].contains(report.problem) {
                Button("Show Crash Files") { pack(crash, report) }.buttonStyle(QuietButton(large: true)).disabled(isPacking)
                    .help("Puts the game’s crash dump and the engine’s log in one file, to attach to the issue")
            }
            if report != nil { Button(isCopied ? "Copied" : "Copy") { copy() }.buttonStyle(QuietButton(large: true)) }
        }
        .animation(.smooth(duration: 0.28), value: problem == nil)
        .task {
            speed = PlayReport.load(for: game.id)
            icon = await Task.detached { [game] in GameShortcuts.icon(for: game.id, side: 88) }.value
            await model.mods.look(at: game)
            crash = await Task.detached { [game] in CrashFiles.newest(for: game) }.value
        }
    }

    private func choice(_ choice: ProblemReport.Problem) -> some View {
        let isChosen = problem == choice, shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { problem = choice } label: {
            VStack(spacing: 8) {
                Image(systemName: choice.symbol).font(.system(size: 18, weight: .medium)).frame(height: 22)
                Text(choice.short).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(isChosen ? Color.black.opacity(0.85) : .white.opacity(0.85))
            .frame(maxWidth: .infinity).padding(.horizontal, 6).frame(height: 78)
            .background(isChosen ? Color.white : Color.white.opacity(0.06), in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain).help(choice.title).accessibilityLabel(choice.title).accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func details(_ report: ProblemReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Where did it happen? (optional)", text: $note, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(2...4)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: note) { if note.count > ProblemReport.longestNote { note = String(note.prefix(ProblemReport.longestNote)) } }
            // All of it, since it is about to be public.
            Text(report.text)
                .font(Theme.mono(11.5)).foregroundStyle(.white.opacity(0.7)).lineSpacing(3).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 12)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text("This is the whole report. Port doesn’t send it: paste it into the GitHub page that opens. Issues there are public and show your GitHub name."
                 + (crash != nil && [.start, .closed, .frozen].contains(report.problem) ? " The game left a crash file, which says far more: Show Crash Files packs it with the engine’s log for you to attach. A crash file can hold names and folders from this Mac." : ""))
                .font(.system(size: 11.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Packs the crash files off the main thread and shows the archive in the Finder.
    private func pack(_ crash: CrashFiles, _ report: ProblemReport) {
        isPacking = true
        Task {
            let archive = await Task.detached { crash.archive(named: report.game.name, report: report.text) }.value
            isPacking = false
            if let archive { model.reveal(archive) }
        }
    }

    private var isCopied: Bool { copied != nil && copied == report?.text }

    private func copy() {
        guard let text = report?.text else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = text
    }

    private var send: some View {
        Button("Copy and Open GitHub") {
            copy()
            NSWorkspace.shared.open(URL(string: "https://github.com/heysonder/port/issues/new")!)
        }
        .buttonStyle(SolidButton()).disabled(report == nil)
    }
}
