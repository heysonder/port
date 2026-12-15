import SwiftUI

/// First run: one button, then one progress bar for the whole setup.
struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let setup = model.setup
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Windows Steam,\non your Mac.")
                    .font(.system(size: 30, weight: .semibold))
                    .lineSpacing(1)
                Text("One-time setup. A few minutes, and nothing else pops up.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.dim)
            }
            if setup.isRunning {
                VStack(alignment: .leading, spacing: 10) {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.raised)
                            Capsule().fill(.white).frame(width: max(4, geometry.size.width * setup.progress))
                        }
                    }
                    .frame(height: 4)
                    .animation(.easeOut(duration: 0.4), value: setup.progress)
                    HStack {
                        Text(setup.current?.title ?? "")
                        Spacer()
                        Text("\(Int(setup.progress * 100))%").font(Theme.mono(12))
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.dim)
                }
            } else {
                HStack(spacing: 14) {
                    Button(setup.failure == nil ? "Set Up" : "Try Again") { setup.start() }
                        .buttonStyle(SolidButton())
                    if setup.failure != nil {
                        Button("Show Log") { model.reveal(Paths.logs.appendingPathComponent("setup.log")) }
                            .buttonStyle(QuietButton())
                    }
                }
                if let failure = setup.failure {
                    Text(failure)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.red.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(width: 440)
    }
}
