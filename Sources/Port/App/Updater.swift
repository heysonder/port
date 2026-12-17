import AppKit
import CryptoKit

/// A release of Port on GitHub.
struct Update: Equatable {
    let version: String
    let notes: String
    let page: URL
    let archive: URL
    /// Made when it was released, with a key only Port's maker has.
    let signature: URL
    let size: Int64
}

/// Finds newer versions among Port's GitHub releases, and puts one in place of this one when asked.
@MainActor @Observable
final class Updater {
    enum Stage: Equatable { case idle, downloading(Double), installing, failed(String) }

    private(set) var available: Update?
    private(set) var stage = Stage.idle
    private(set) var isChecking = false
    /// How the last check went, for Settings.
    private(set) var lastCheck: String?

    static let repository = "heysonder/port"
    /// PORT_UPDATE_FEED stands in for GitHub when rehearsing an update. The signature still has to be right.
    private static var feed: URL {
        ProcessInfo.processInfo.environment["PORT_UPDATE_FEED"].flatMap(URL.init(string:)) ?? URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    }
    nonisolated static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    /// The other half of the key releases are signed with; see scripts/release.sh. An update that doesn't match is refused.
    nonisolated private static var publicKey: String { Bundle.main.object(forInfoDictionaryKey: "PortUpdateKey") as? String ?? "" }

    func check() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let release = try await Self.latest()
            available = release.flatMap { Self.isNewer($0.version, than: Self.current) ? $0 : nil }
            lastCheck = available.map { "Port \($0.version) is out." } ?? "Port is up to date."
        } catch {
            lastCheck = "Couldn't check just now."
        }
    }

    /// The answer to choosing Check for Updates when there is nothing to install.
    func tellLastCheck() {
        let alert = NSAlert()
        alert.messageText = lastCheck ?? "Couldn't check just now."
        alert.informativeText = "You have Port \(Self.current)."
        alert.runModal()
    }

    private static func latest() async throws -> Update? {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }   // nothing released yet
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any], let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)) else { throw URLError(.cannotParseResponse) }
        let files = json["assets"] as? [[String: Any]] ?? []
        func file(_ name: String) -> (url: URL, size: Int64)? {
            guard let file = files.first(where: { $0["name"] as? String == name }),
                  let url = (file["browser_download_url"] as? String).flatMap(URL.init(string:)) else { return nil }
            return (url, (file["size"] as? NSNumber)?.int64Value ?? 0)
        }
        guard let archive = file("Port.zip"), let signature = file("Port.zip.sig") else { return nil }
        return Update(version: tag.trimmingCharacters(in: CharacterSet(charactersIn: "v")), notes: json["body"] as? String ?? "",
                      page: page, archive: archive.url, signature: signature.url, size: archive.size)
    }

    /// "1.10" is newer than "1.9".
    nonisolated static func isNewer(_ version: String, than other: String) -> Bool {
        version.compare(other, options: .numeric) == .orderedDescending
    }

    /// Downloads it, checks it came from Port's maker, swaps it in and opens it. Whatever goes wrong, this copy stays.
    func install(_ update: Update) async {
        guard stage == .idle || { if case .failed = stage { true } else { false } }() else { return }
        stage = .downloading(0)
        do {
            let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: Bundle.main.bundleURL, create: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let archive = folder.appendingPathComponent("Port.zip")
            let (signature, _) = try await URLSession.shared.data(from: update.signature)
            try await download(update.archive, to: archive, size: update.size)
            stage = .installing
            let app = try await Task.detached { try Self.unpack(archive, signature: signature, in: folder, version: update.version) }.value
            _ = try FileManager.default.replaceItemAt(Bundle.main.bundleURL, withItemAt: app)
            reopen()
        } catch let problem as Problem {
            stage = .failed(problem.message)
        } catch {
            stage = .failed("The update couldn't be put in place (\(error.localizedDescription)). You can download it from GitHub instead.")
        }
    }

    private struct Problem: Error { let message: String }

    private func download(_ url: URL, to file: URL, size: Int64) async throws {
        let (bytes, response) = try await URLSession.shared.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem(message: "GitHub didn't send the update. Try again in a bit.") }
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try await Task.detached {   // a byte at a time is too much for the main thread
            var buffer = Data(), written: Int64 = 0
            buffer.reserveCapacity(1 << 20)
            for try await byte in bytes {
                buffer.append(byte)
                guard buffer.count == 1 << 20 else { continue }
                try handle.write(contentsOf: buffer)
                written += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                let done = written
                await MainActor.run { self.stage = .downloading(size > 0 ? min(1, Double(done) / Double(size)) : 0) }
            }
            try handle.write(contentsOf: buffer)
        }.value
    }

    nonisolated private static func unpack(_ archive: URL, signature: Data, in folder: URL, version: String) throws -> URL {
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: publicKey) ?? Data())
        let text = String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let signature = Data(base64Encoded: text), key.isValidSignature(signature, for: try Data(contentsOf: archive, options: .mappedIfSafe)) else {
            throw Problem(message: "The download doesn't carry Port's signature, so it wasn't installed.")
        }
        let unpacked = folder.appendingPathComponent("unpacked")
        _ = Shell.output("/usr/bin/ditto", ["-xk", archive.path, unpacked.path])
        let app = unpacked.appendingPathComponent("Port.app")
        // The signature covers the file, not what it claims to be: an old release mustn't pass for a new one.
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version, isNewer(version, than: current) else {
            throw Problem(message: "The download isn't the version it says it is, so it wasn't installed.")
        }
        return app
    }

    /// A shell waits for this copy to be gone and opens the new one, which has the same place.
    private func reopen() {
        let process = Shell.process(URL(fileURLWithPath: "/bin/sh"),
                                    ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"", "sh", "\(getpid())", Bundle.main.bundleURL.path])
        try? process.run()
        if let app = NSApp, app.isRunning { app.terminate(nil) } else { exit(0) }
    }
}
