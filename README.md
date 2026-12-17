# Port

Play your Windows Steam games on a Mac with Apple silicon.

Port is a native SwiftUI app around a Wine engine. It sets up Windows Steam by itself, shows your library, and starts
games with one click.

![Port's Home page, with Deadlock ready to play](docs/images/home.png)

- **Library, Discover and game pages** with artwork, updates, achievements and play time
- **Quiet installs**: games you own install without opening Steam
- **MetalFX** for games with DLSS, in the games it has been tried with
- **Raw mouse input**, straight from the mouse
- **Play ratings** measured from how a game really ran on your Mac

| | |
|---|---|
| ![A game's page](docs/images/gta.png) | ![Every achievement of a game](docs/images/achievements.png) |
| ![Deadlock's page, with its play rating](docs/images/deadlock.png) | ![First-time setup](docs/images/setup.png) |

Port is free. It isn't made or endorsed by Valve, Apple, CodeWeavers or the Wine project.

## Installing

You need an Apple silicon Mac, macOS 14 or newer, and about 3 GB plus room for your games.

1. Download `Port.dmg` from [Releases](https://github.com/heysonder/port/releases/latest) and drag Port into Applications.
2. Open it. If macOS stops it, go to System Settings > Privacy & Security and click **Open Anyway** next to Port.
3. Click **Set Up**. Port installs its engine and Steam, and Rosetta if your Mac doesn't have it, while you pick how it looks.
4. Sign in to Steam, and play.

Port looks for new versions on GitHub and shows a button when there is one.

## What doesn't work

- Games with kernel-level anti-cheat, such as Valorant and Fortnite, and GTA Online.
- Programs that make system calls directly instead of through Windows' own libraries.
- Valve doesn't support running Steam this way.
- Port needs Rosetta, which Apple has said it is winding down after macOS 27.

## Privacy

Port has no account, analytics or server of its own. It talks to Steam for your library, artwork and news, and to
GitHub to look for updates. You sign in to Steam in Steam's own window; Port never sees your password. Everything it
keeps is in `~/Library/Application Support/Port`.

## Building it

Open `Port.xcodeproj`, or see [docs/RELEASING.md](docs/RELEASING.md). How it works, with every change made to Wine
and why, is in [docs/ENGINEERING.md](docs/ENGINEERING.md).

## Licenses

Port's source is here to read and to build for yourself, but it isn't open source: sharing it or reusing it needs
permission. See [LICENSE](LICENSE). The changes to Wine in `engine/patches` are under Wine's license,
the [LGPL 2.1 or later](Sources/Port/Licenses/LGPL-2.1.txt). Releases also include Apple's D3DMetal, unmodified, under
[Apple's license](Sources/Port/Licenses/Apple%20Game%20Porting%20Toolkit%20License.pdf), which allows sharing it only
non-commercially, and the libraries in the [third-party notices](Sources/Port/Licenses/Third-Party%20Notices.txt).
