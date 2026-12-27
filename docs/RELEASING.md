# Building and releasing Port

## Building

Open `Port.xcodeproj` and run. From a terminal:

```
engine/build.sh                # once: builds the engine from source and installs it (about ten minutes, 6 GB)
engine/build.sh --fresh        # again from the download and engine/patches-26: for a release, or after the patches change
scripts/build.sh --install     # Port.app into /Applications, signed ad hoc
```

An ordinary build uses the engine already installed in `~/Library/Application Support/Port`. The project picks up
every file under `Sources/Port` by itself.

## A release

Pick the app's version (`1.1`) and the engine's (`26.4`: the year, then a count of that year's engines; Iridium 26.4 is the first with a number like this, after 26.3.0-3, and 2027 starts at 27.1).
Raise the engine's count whenever the engine changes, because that is how an updated Port knows to replace it.

**With a Developer ID** (needs the paid Apple Developer Program; opens without a warning):

1. `scripts/stage-engine.sh 26.4`. The archive packs the engine this leaves in `build/engine`.
2. In Xcode, set the version under General, and your team under Signing & Capabilities.
3. Product > Archive, then Distribute App > Direct Distribution. Xcode signs it, has Apple notarize it, and
   exports the app.
4. `scripts/release.sh 1.3 26.4 path/to/Port.app`

**Without one:** `scripts/release.sh 1.3 26.4`. Whoever downloads it has to allow it once in System Settings >
Privacy & Security.

Either way `build/release` then holds `Port.dmg` for people, and `Port.zip` with `Port.zip.sig` for Port itself.
Publish all three, tagged `v1.1`:

```
cd build/release
gh release create v1.1 'Port.dmg#Download Port for Mac (Port.dmg)' 'Port.zip#Only for automatic updates (Port.zip)' \
  'Port.zip.sig#Only for automatic updates (Port.zip.sig)' --title "Port 1.1" --notes-file notes.md
```

Write only what is new in the notes: Port shows them in its update window, to people who already have it. How to install
it is in the README and on the file names.

## How updates reach people

Port asks GitHub for the latest release when it opens and every six hours. If its version is newer, a button appears
in the toolbar. Clicking it shows the release's notes; Update and Reopen downloads `Port.zip`, checks `Port.zip.sig`,
puts the new app in place of the old one and opens it. A newer engine inside is unpacked the next time Steam starts.

The signature is made with a key that exists only in the maker's login keychain ("Port update key"). The app holds the
public half, `PortUpdateKey` in `Resources/Info.plist`, which can check a signature but not make one. A fork that
publishes its own releases needs its own pair (`swift scripts/update-key.swift new`) and its own `Updater.repository`.

To rehearse an update, serve a `latest.json` shaped like GitHub's answer and run
`PORT_UPDATE_FEED=http://127.0.0.1:8000/latest.json Port.app/Contents/MacOS/Port --update`.
To rehearse a first setup: `PORT_HOME=/tmp/port-test build/Port.app/Contents/MacOS/Port --setup`.
