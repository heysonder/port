import SwiftUI

/// How well the game plays in Port, as one of its badges. Clicking it shows the numbers, and takes your own rating.
struct RatingBadge: View {
    @Environment(AppModel.self) private var model
    let game: Game
    let rating: PlayRating
    let report: PlayReport?

    private var color: Color {
        switch rating {
        case .excellent: Color(red: 0.4, green: 0.85, blue: 1)
        case .great: Theme.live
        case .good: Color(red: 0.72, green: 0.88, blue: 0.4)
        case .okay: Color(red: 1, green: 0.8, blue: 0.35)
        case .rough: Color(red: 1, green: 0.5, blue: 0.4)
        }
    }

    private var name: String { rating.title + (report.map { " · \(Int($0.fps.rounded())) fps" } ?? "") }

    private var meaning: String { rating.meaning + (report == nil ? " This is your own rating." : "") }

    private func numbers(_ report: PlayReport) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            number("Average", "\(Int(report.fps.rounded())) fps")
            number("Slowest moments", "\(Int(report.slowest.rounded())) fps")
            number("Freezes", report.freezes == 0 ? "None" : "\(report.freezes)")
            number("Measured over", report.minutes == 1 ? "1 minute" : report.minutes < 60 ? "\(report.minutes) minutes"
                   : (Double(report.minutes) / 60).formatted(.number.precision(.fractionLength(0...1))) + " hours")
        }
        .font(.system(size: 12)).padding(.top, 6)
    }

    private func number(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(value).fontWeight(.medium).monospacedDigit()
        }
    }

    var body: some View {
        BadgeView(badge: Badge(name: name, symbol: "gauge.with.needle.fill", meaning: meaning, tint: color)) {
            if let report { numbers(report) }
            Picker("Rating", selection: Binding(get: { model.settings.ratings[game.id] }, set: { model.settings.ratings[game.id] = $0 })) {
                if report != nil { Text("Measured by Port").tag(PlayRating?.none) }
                ForEach(PlayRating.allCases, id: \.self) { Text("Mine: \($0.title)").tag(Optional($0)) }
            }
            .labelsHidden().controlSize(.small).padding(.top, 5)
        }
    }
}
