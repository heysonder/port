import AppKit

/// The disk image Port came on. Once Port is opened from anywhere else (dragged to Applications), the disk image is
/// ejected, so it doesn't stay in Finder's sidebar and on the desktop.
enum Installer {
    static func ejectDiskImage() {
        let me = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        let keys: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsLocalKey, .volumeIsReadOnlyKey]
        Task.detached(priority: .utility) {
            let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
            for volume in volumes {
                guard let values = try? volume.resourceValues(forKeys: Set(keys)),
                      values.volumeIsEjectable == true, values.volumeIsLocal == true, values.volumeIsReadOnly == true else { continue }
                // Only a disk image of Port itself, and never the one Port is running from.
                let app = volume.appendingPathComponent("Port.app")
                guard !me.hasPrefix(volume.resolvingSymlinksInPath().path + "/"),
                      Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier else { continue }
                try? NSWorkspace.shared.unmountAndEjectDevice(at: volume)
            }
        }
    }
}
