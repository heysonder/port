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

    private var report: ProblemReport? {
        problem.map {
            ProblemReport(game: game, problem: $0, note: note, speed: speed,
                          hasMods: model.mods.found[game.id]?.contains(where: \.isOn) ?? false)
        }
    }

    var body: some View {
        PanelFrame(height: 600, close: "Close", main: AnyView(copy)) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("What went wrong in \(game.name)?").font(.system(size: 20, weight: .bold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Port sends nothing. Copy the report, then paste it where you want help, such as a [new issue on Port’s GitHub page](https://github.com/heysonder/port/issues/new). Issues there are public and show your GitHub name.")
                            .font(.system(size: 12.5)).foregroundStyle(Theme.dim).tint(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                    }
                    BadgeFlow(spacing: 8) { ForEach(ProblemReport.Problem.allCases, id: \.self) { choice($0) } }
                    if let report {
                        TextField("Anything to add? Where in the game it happened, for example.", text: $note, axis: .vertical)
                            .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(2...4)
                            .padding(.horizontal, 14).padding(.vertical, 11)
                            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .onChange(of: note) { if note.count > ProblemReport.longestNote { note = String(note.prefix(ProblemReport.longestNote)) } }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("The whole report").font(.system(size: 13, weight: .semibold))
                            Text(report.text)
                                .font(Theme.mono(12)).foregroundStyle(.white.opacity(0.8)).lineSpacing(4).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                                .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
                            Text("Nothing in it says who you are, unless you write it above.").font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(28)
            }
        } buttons: {}
        .onAppear { problem = Self.firstProblem }
        .task {
            speed = PlayReport.load(for: game.id)
            await model.mods.look(at: game)
        }
    }

    /// Already chosen, for rendering the panel to an image.
    static var firstProblem: ProblemReport.Problem?

    private func choice(_ choice: ProblemReport.Problem) -> some View {
        let isChosen = problem == choice
        return Button { problem = choice } label: {
            Text(choice.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(isChosen ? 1 : 0.8))
                .padding(.horizontal, 13).padding(.vertical, 8)
                .background(Color.white.opacity(isChosen ? 0.16 : 0.06), in: Capsule())
                .overlay { Capsule().strokeBorder(Color.white.opacity(isChosen ? 0.55 : 0.08), lineWidth: isChosen ? 1.5 : 1) }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var copy: some View {
        Button(copied != nil && copied == report?.text ? "Copied" : "Copy Report") {
            guard let text = report?.text else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = text
        }
        .buttonStyle(SolidButton()).disabled(report == nil)
    }
}
