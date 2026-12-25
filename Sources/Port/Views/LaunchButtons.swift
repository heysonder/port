import SwiftUI

/// One button for the whole launch: Play becomes what is happening, in the same place and color, and stops it when
/// clicked; while the game is open it is Quit Game. Going back to the game is the Dock's and Command-Tab's job.
struct LaunchButtons: View {
    @Environment(AppModel.self) private var model
    let game: Game
    let accent: GameAccent
    @State private var launchedAt = Date.distantPast

    private var state: AppModel.GameState? { model.states[game.id] }

    var body: some View {
        let progress: String? = if case .starting(let message) = state { message } else if state == .quitting { "Quitting…" } else if state == nil { game.downloadStatus } else { nil }
        let stops = state != nil && state != .quitting && progress != nil
        Button {
            switch state {
            case .playing: model.end(game)
            case .stuck: model.restart(game)
            case .quitting: break
            case .starting: if Date().timeIntervalSince(launchedAt) > 1 { model.end(game) }   // not for a double click on Play
            case nil:
                guard game.isInstalled else { return }
                launchedAt = Date()
                model.play(game)
            }
        } label: {
            BusyLabel(text: progress ?? (state == .playing ? (model.wasAskedAndStayed(game.id) ? "Force Quit" : "Quit Game") : state == .stuck ? "Try Again" : "Play"),
                      isBusy: progress != nil, stops: stops, color: accent.text)
        }
        .buttonStyle(SolidButton(accent: accent))
        .animation(.snappy(duration: 0.3), value: state)
        .disabled(state == nil && progress == nil && game.cantRun)
        .help(stops ? "Click to cancel" : "")
        if state == .stuck {
            Button("Quit Game") { model.forceQuit(game) }.buttonStyle(QuietButton(large: true)).transition(.opacity)
        } else if state == .quitting, model.slowToQuit.contains(game.id) {   // it isn't getting there by itself
            Button("Force Quit") { model.forceQuit(game) }.buttonStyle(QuietButton(large: true)).transition(.opacity)
        }
    }
}

/// Above a game's buttons when its launch got stuck: what happened, and what the buttons beside it do about it.
/// Its own panel, so that it reads as news about the game rather than as one more button.
struct StuckNotice: View {
    @Environment(AppModel.self) private var model
    let game: Game

    var body: some View {
        if model.states[game.id] == .stuck {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.warning)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(game.name) got stuck while starting")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                    Text("It stopped answering before its window opened. Try Again starts it over; Quit Game ends it.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Write a Report…") { model.open(.report(game, .start)) }.buttonStyle(QuietButton()).padding(.top, 6)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: 420, alignment: .leading)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .background(Theme.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.warning.opacity(0.35), lineWidth: 1))
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }
}

/// A button's words, with a ring turning beside them while something is under way.
struct BusyLabel: View {
    let text: String
    let isBusy: Bool
    /// Clicking it stops what is under way.
    var stops = false
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            if isBusy {
                TimelineView(.animation) { timeline in
                    Circle().trim(from: 0, to: 0.7)
                        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360))
                }
                .frame(width: 12, height: 12)
                .transition(.scale.combined(with: .opacity))
            }
            Text(text).monospacedDigit().contentTransition(.interpolate).lineLimit(1)
            if stops {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(color.opacity(0.6))
                    .accessibilityLabel("Cancel").transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.3), value: text)
    }
}
