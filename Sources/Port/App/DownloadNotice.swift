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
