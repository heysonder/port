# Port

Play Windows Steam games on your Mac.

![Port's Home page](docs/images/home.png)

## Install

You need a Mac with Apple silicon, macOS 14 or later, and about 3 GB plus room for your games.

1. [Download Port](https://github.com/heysonder/port/releases/latest/download/Port.dmg) and drag it into Applications.
2. Open it and click **Set Up**.
3. Sign in to Steam and play.

Port sets up everything else, and tells you when there's a new version.

## What you get

- Your Steam library, with a page for every game
- One-click installs, with Steam out of sight
- Achievements, play time and news
- A rating of how well each game ran on your Mac
- MetalFX in supported games, and raw mouse input

| | |
|---|---|
| ![A game's page](docs/images/gta.png) | ![Achievements](docs/images/achievements.png) |
| ![Deadlock's page](docs/images/deadlock.png) | ![First-time setup](docs/images/setup.png) |

## What doesn't work

- GTA Online, and games with kernel-level anti-cheat, such as Valorant and Fortnite
- Some other games: this isn't something Valve supports
- Macs without Rosetta, which Apple is winding down after macOS 27

## Privacy

Port has no accounts and no tracking. You sign in on Steam's own window, so Port never sees your password.

## More

[How it works](docs/ENGINEERING.md) · [Building a release](docs/RELEASING.md) · [Third-party notices](Sources/Port/Licenses/Third-Party%20Notices.txt)

You may read Port's code and build it for yourself, but not share or reuse it: see the [license](LICENSE). The changes to
Wine in `engine/patches` are [LGPL](engine/patches/LICENSE).

Port is free, and isn't made or endorsed by Valve, Apple, CodeWeavers or the Wine project.
