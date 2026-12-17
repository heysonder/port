import SwiftUI

/// The Mac's disk with Port's share of it, then that share opened up.
struct StorageSettings: View {
    @Environment(AppModel.self) private var model
    @State private var storage: Storage?
    @State private var pointedAt: String?

    private static let portColor = Color(red: 0.93, green: 0.33, blue: 0.42)

    var body: some View {
        Form {
            if let storage {
                Section {
                    disk(storage)
                }
                Section("What Port uses") {
                    bar(storage.parts.enumerated().map { Slice(id: $1.id, bytes: $1.bytes, color: color($1, $0)) }, of: storage.port, height: 22)
                        .padding(.vertical, 6)
                    ForEach(Array(storage.parts.enumerated()), id: \.element.id) { index, part in row(part, color(part, index)) }
                }
            } else {
                Section {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Measuring…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                }
            }
        }
        .task {
            storage = await Task.detached(priority: .userInitiated) { Storage.measure() }.value
        }
    }

    private func disk(_ storage: Storage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(storage.disk).font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(label(storage.free)) free of \(label(storage.total))").foregroundStyle(.secondary)
            }
            bar([Slice(id: "rest", bytes: storage.rest, color: .white.opacity(0.42)), Slice(id: "port", bytes: storage.port, color: Self.portColor)], of: storage.total, height: 30)
            HStack(spacing: 22) {
                key("Everything else on your Mac", storage.rest, .white.opacity(0.42))
                key("Port", storage.port, Self.portColor)
                key("Free", storage.free, .white.opacity(0.1))
            }
        }
        .padding(.vertical, 6)
    }

    private func key(_ name: String, _ bytes: Int64, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Circle().fill(color).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 12))
                Text(label(bytes)).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    private struct Slice: Identifiable {
        let id: String
        let bytes: Int64
        let color: Color
    }

    /// A slice for each, with whatever is left over as the empty track.
    private func bar(_ slices: [Slice], of whole: Int64, height: CGFloat) -> some View {
        GeometryReader { space in
            HStack(spacing: 2) {
                ForEach(slices) { slice in
                    Rectangle().fill(slice.color)
                        .opacity(pointedAt == nil || pointedAt == slice.id || !slices.contains { $0.id == pointedAt } ? 1 : 0.35)
                        .frame(width: max(3, (space.size.width - CGFloat(slices.count) * 2) * CGFloat(slice.bytes) / CGFloat(max(whole, 1))))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: height)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: height / 3.4, style: .continuous))
        .animation(.easeOut(duration: 0.12), value: pointedAt)
        .accessibilityHidden(true)   // the rows say the same
    }

    private func row(_ part: Storage.Part, _ color: Color) -> some View {
        HStack(spacing: 11) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color).frame(width: 11, height: 11)
            VStack(alignment: .leading, spacing: 1) {
                Text(part.name)
                Text(part.detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Text(label(part.bytes)).foregroundStyle(.secondary).monospacedDigit()
            Button { model.reveal(part.folder) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help("Show in Finder").accessibilityLabel("Show \(part.name) in Finder")
        }
        .contentShape(Rectangle())
        .onHover { pointedAt = $0 ? part.id : pointedAt == part.id ? nil : pointedAt }
    }

    private func color(_ part: Storage.Part, _ index: Int) -> Color {
        switch part.kind {
        case .game: [Self.portColor, Color(red: 0.98, green: 0.55, blue: 0.36), Color(red: 0.97, green: 0.76, blue: 0.36), Color(red: 0.85, green: 0.45, blue: 0.75)][index % 4]
        case .steam: Color(red: 0.36, green: 0.62, blue: 0.95)
        case .windows: Color(red: 0.35, green: 0.78, blue: 0.85)
        case .saves: Color(red: 0.42, green: 0.82, blue: 0.56)
        case .shaders: Color(red: 0.62, green: 0.52, blue: 0.95)
        case .engine: Color(red: 0.75, green: 0.68, blue: 0.6)
        case .backups: Color(white: 0.6)
        case .other: Color(white: 0.42)
        }
    }

    private func label(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}
