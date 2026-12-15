import Foundation

/// Tells the Discord app on this Mac what is being played ("Rich Presence").
///
/// Discord can't work it out by itself: a game in Port looks to macOS like a program called "wine". Discord
/// listens on a local socket for apps to report their own status, so Port reports the game. Nothing leaves
/// the Mac except through Discord itself, and the status disappears when Port disconnects or quits.
actor DiscordPresence {
    /// The "Port" application in Discord's developer portal; its name is what Discord shows the status under.
    private static let clientID = "1572178873074978948"

    private var socket: Int32 = -1

    /// Shows "Playing <name>" with the time it started and a picture.
    func show(_ name: String, since start: Date, image: URL?) {
        var activity: [String: Any] = [
            "type": 0,                      // playing
            "details": name,
            "status_display_type": 2,       // headline the game's name, not the app's
            "timestamps": ["start": Int(start.timeIntervalSince1970)],
        ]
        if let image { activity["assets"] = ["large_image": image.absoluteString, "large_text": name] }
        setActivity(activity)
    }

    func clear() {
        guard socket >= 0 else { return }   // never connected: nothing to clear
        setActivity(nil)
    }

    private func setActivity(_ activity: [String: Any]?) {
        let command: [String: Any] = [
            "cmd": "SET_ACTIVITY",
            "args": ["pid": Int(getpid()), "activity": activity.map { $0 as Any } ?? NSNull()],
            "nonce": UUID().uuidString,
        ]
        // Discord may have been quit and reopened since the last update, so allow one reconnect.
        for _ in 0..<2 {
            if socket < 0, !connect() { return }
            if send(opcode: 1, command), receive() != nil { return }
            disconnect()
        }
    }

    // MARK: Discord's local protocol: frames of (opcode, length, JSON) over a Unix socket

    private func connect() -> Bool {
        let folder = NSTemporaryDirectory()
        for index in 0..<10 {
            let path = folder + "discord-ipc-\(index)"
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard descriptor >= 0 else { continue }
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            let bytes = Array(path.utf8)
            guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { close(descriptor); continue }
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
            let connected = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
                }
            }
            guard connected else { close(descriptor); continue }
            var timeout = timeval(tv_sec: 3, tv_usec: 0)   // never let a stuck Discord hold Port up
            setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            var on: Int32 = 1
            setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            socket = descriptor
            if send(opcode: 0, ["v": 1, "client_id": Self.clientID]), receive() != nil { return true }
            disconnect()
        }
        return false
    }

    private func disconnect() {
        if socket >= 0 { close(socket) }
        socket = -1
    }

    private func send(opcode: UInt32, _ payload: [String: Any]) -> Bool {
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return false }
        var frame = Data()
        withUnsafeBytes(of: opcode.littleEndian) { frame.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(body.count).littleEndian) { frame.append(contentsOf: $0) }
        frame.append(body)
        return frame.withUnsafeBytes { Darwin.write(socket, $0.baseAddress, frame.count) } == frame.count
    }

    /// Reads one frame. Port doesn't use the reply; reading it keeps Discord's side of the socket from filling.
    private func receive() -> Data? {
        guard let header = read(8) else { return nil }
        let length = header.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }.littleEndian
        guard length < 1 << 20 else { return nil }
        return read(Int(length))
    }

    private func read(_ count: Int) -> Data? {
        var data = Data(count: count)
        var filled = 0
        while filled < count {
            let got = data.withUnsafeMutableBytes { Darwin.read(socket, $0.baseAddress! + filled, count - filled) }
            guard got > 0 else { return nil }
            filled += got
        }
        return data
    }
}
