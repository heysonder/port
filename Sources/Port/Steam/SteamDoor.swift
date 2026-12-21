import Foundation

/// Answering a question of Steam's for it.
///
/// Steam's interface is a web page inside Steam. When a file named `.cef-enable-remote-debugging` is in Steam's
/// folder as Steam starts, Steam opens a door to that page on this Mac (127.0.0.1:8080, the door a browser's
/// developer tools use), and through it Port can say what the player chose, as Steam's own window would.
///
/// Every program on this Mac can use the door while it is open, and Steam has no narrower one. So it is kept shut:
/// Port learns of a question from Steam's log, asks in its own window, and only then starts Steam again with the
/// door open, to hand over the answer. The Steam after that one starts with the door shut again. See
/// `AppModel.answer(_:with:)`.
enum SteamDoor {
    /// A launch that has stopped for an answer.
    struct Waiting: Equatable, Sendable {
        let action: Int
        let game: Int
        /// What Steam calls the step, such as `SynchronizingCloud`.
        let request: String
        /// What about it, such as `cloudconflict`.
        let details: String

        var cloudQuestion: CloudQuestion? { request == "SynchronizingCloud" ? CloudQuestion(rawValue: details) : nil }
    }

    /// What Steam stops a launch to ask about cloud saves, as far as Port can ask it instead. The names are Steam's.
    enum CloudQuestion: String, CaseIterable, Sendable {
        /// The save on this Mac and the one in Steam Cloud disagree.
        case conflict = "cloudconflict"
        /// Steam Cloud couldn't be reached, or a file couldn't be copied: "Unable to Sync".
        case syncFailed = "syncfailed"
    }

    /// What can be said to those. The names are Steam's.
    enum Reply: String, Sendable {
        case keepMac = "KeepLocal", keepCloud = "KeepRemote"
        /// Play without syncing.
        case playAnyway = "IgnoreCloud"

        /// The question this answers. Steam takes any reply to either, and "play anyway" must never settle a conflict
        /// the player hasn't been asked about.
        var question: CloudQuestion { self == .playAnyway ? .syncFailed : .conflict }
    }

    private static var marker: URL { Paths.steam.appendingPathComponent(".cef-enable-remote-debugging") }
    private static let address = "http://127.0.0.1:8080/json"

    /// Steam looks for the file when it starts, so this is for the Steam that starts next.
    static func set(open: Bool) {
        if open { try? Data().write(to: marker) } else { try? FileManager.default.removeItem(at: marker) }
    }

    /// Whether Steam answers through the door.
    static func isOpen() async -> Bool { await evaluate("typeof SteamClient.Apps.ContinueGameAction") as? String == "function" }

    /// The launches waiting for an answer now. Empty when there are none, and when the door is shut.
    static func waiting() async -> [Waiting] {
        let script = """
        SteamClient.Apps.GetActiveGameActions().then(all => Promise.all(all.map(a => new Promise(done => {
            const one = { action: a.nGameActionID, game: String(a.gameid), request: a.strTaskName || "", details: a.strTaskDetails || "" };
            const late = setTimeout(() => done(null), 1500);
            SteamClient.Apps.GetGameActionDetails(a.nGameActionID, d => { clearTimeout(late); done(d && d.bWaitingForUI ? one : null); });
        })))).then(all => JSON.stringify(all.filter(Boolean)))
        """
        guard let text = await evaluate(script) as? String, let data = text.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap { one in
            guard let action = one["action"] as? Int, let game = (one["game"] as? String).flatMap(Int.init) else { return nil }
            return Waiting(action: action, game: game, request: one["request"] as? String ?? "", details: one["details"] as? String ?? "")
        }
    }

    /// Hands Steam the answer, and the launch goes on. False when Steam could not be told.
    static func answer(_ waiting: Waiting, with reply: Reply) async -> Bool {
        await evaluate("SteamClient.Apps.ContinueGameAction(\(waiting.action), '\(reply.rawValue)'), 'told'") as? String == "told"
    }

    /// Calls the launch off, as Cancel in Steam's own window does.
    static func cancel(_ waiting: Waiting) async {
        _ = await evaluate("SteamClient.Apps.CancelGameAction(\(waiting.action)), 'told'")
    }

    /// Runs a line of JavaScript in Steam's interface and gives back what it comes to. Nil when the door is shut,
    /// when something else has the port, and when Steam takes more than a few seconds.
    private static func evaluate(_ expression: String) async -> Any? {
        var request = URLRequest(url: URL(string: address)!)
        request.timeoutInterval = 2
        guard let (list, _) = try? await URLSession.shared.data(for: request),
              let pages = try? JSONSerialization.jsonObject(with: list) as? [[String: Any]],
              let page = pages.first(where: { $0["title"] as? String == "SharedJSContext" }),
              let socket = (page["webSocketDebuggerUrl"] as? String).flatMap(URL.init(string:)),
              socket.host == "127.0.0.1" || socket.host == "localhost" else { return nil }
        let task = URLSession.shared.webSocketTask(with: socket)
        task.resume()
        defer { task.cancel(with: .normalClosure, reason: nil) }
        let question: [String: Any] = ["id": 1, "method": "Runtime.evaluate",
                                       "params": ["expression": expression, "awaitPromise": true, "returnByValue": true]]
        guard let body = try? JSONSerialization.data(withJSONObject: question),
              (try? await task.send(.string(String(decoding: body, as: UTF8.self)))) != nil else { return nil }
        let giveUp = Task { try? await Task.sleep(for: .seconds(5)); task.cancel(with: .goingAway, reason: nil) }
        defer { giveUp.cancel() }
        while let message = try? await task.receive() {
            guard case .string(let text) = message, let data = text.data(using: .utf8),
                  let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any], reply["id"] as? Int == 1 else { continue }
            return ((reply["result"] as? [String: Any])?["result"] as? [String: Any])?["value"]
        }
        return nil
    }
}
