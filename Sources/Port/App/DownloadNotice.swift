import AppKit
import UserNotifications

/// Port's own notification for a game that has finished downloading. It has no sound of its own: `DownloadSound` is
/// played beside it, also where macOS shows no notification because the user said no or is in a Focus.
/// Steam shows one too, and has no setting for only that one. Its files are left alone: its agreement doesn't allow
/// changing them.
@MainActor
final class DownloadNotice: NSObject, UNUserNotificationCenterDelegate {
    static let shared = DownloadNotice()
    /// Opens a game's page, when its notification is clicked.
    private var open: (Int) -> Void = { _ in }

    /// Listens for clicks, also on a notification that opened Port. Called once, as Port starts.
    func start(opening open: @escaping (Int) -> Void) {
        self.open = open
        UNUserNotificationCenter.current().delegate = self
    }

    /// Asks macOS for permission, once ever: as a first download starts, when it is clear what it is for.
    func askPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    /// Whether macOS keeps Port's notifications off the screen: not allowed, or with the alert style None, which puts
    /// them in Notification Center without a banner. False while macOS has yet to ask.
    func isKeptQuiet() async -> Bool {
        if let preview = ProcessInfo.processInfo.environment["PORT_SNAPSHOT_QUIET"] { return preview == "1" }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .denied || settings.authorizationStatus == .authorized && settings.alertStyle == .none
    }

    /// Port's page under Notifications in System Settings, the only place that can change it.
    func openSystemSettings() {
        let page = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")"
        if let url = URL(string: page) { NSWorkspace.shared.open(url) }
    }

    func show(_ games: [Game]) {
        for game in games {
            let content = UNMutableNotificationContent()
            content.title = game.name
            content.body = "Downloaded and ready to play."
            content.userInfo = ["game": game.id]
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "downloaded-\(game.id)", content: content, trigger: nil))
        }
    }

    /// macOS keeps quiet about the app in front unless told otherwise.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let game = response.notification.request.content.userInfo["game"] as? Int
        Task { @MainActor in
            if let game { self.open(game) }
            NSWorkspace.shared.open(Bundle.main.bundleURL)   // as a click in the Dock: brings the window back if it was closed
        }
        done()
    }
}
