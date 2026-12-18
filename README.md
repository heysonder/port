# Port

Play Windows Steam games on your Mac.

![beta](https://img.shields.io/badge/status-beta-orange) ![license](https://img.shields.io/badge/license-AGPL--3.0-blue) ![AI was used](https://img.shields.io/badge/AI-was%20used-8A2BE2)

![Port's Home page](docs/images/home.png)

> **Port is in beta.** It works well for the games it has been tried with, but some games won't start and an update
> may break something that worked. If one does, please [open an issue](https://github.com/heysonder/port/issues).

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

<p>
  <img src="docs/images/gta.png" width="49%" alt="A game's page">
  <img src="docs/images/deadlock.png" width="49%" alt="Deadlock's page">
</p>

## What doesn't work

- GTA Online, and games with kernel-level anti-cheat, such as Valorant and Fortnite
- Some other games: this isn't something Valve supports
- Macs without Rosetta, which Apple is winding down after macOS 27

## Privacy

Port has no accounts and no tracking. You sign in on Steam's own window, so Port never sees your password.

## How it works

A Windows game expects Windows, an Intel processor and Direct3D. A Mac has none of the three, so Port puts a
translator in front of each.

| The game asks for | What answers |
|---|---|
| Windows | **Wine** carries out each Windows request with its macOS equivalent. Nothing is emulated, and Windows is never installed. |
| Direct3D | **D3DMetal**, from Apple's Game Porting Toolkit, turns the game's drawing into Metal. |
| An Intel processor | **Rosetta** translates the game's Intel code for Apple silicon as it runs. |
| Steam | **Steam for Windows**, the real thing, running inside Wine and kept out of sight. |

Wine and D3DMetal together are Port's engine, Iridium. The app itself is Swift: it sets the engine up, reads your
library, and has Steam install and start games without showing its window.

- **[How each layer works](docs/ENGINEERING.md)**: the game, Wine, D3DMetal, Rosetta and the app, one at a time.
- **[The engine's patches](docs/PATCHES.md)**: all 31 changes Port makes to Wine, and why. Wine doesn't accept
  AI-written code, so Port reports what it finds upstream instead of sending patches.
- **[Building and releasing](docs/RELEASING.md)**

## Credits

Port is a small layer on a great deal of other people's work. Thank you to:

- **[The Wine project](https://www.winehq.org)**, for thirty years of making Windows programs run elsewhere. Port is mostly Wine.
- **[CodeWeavers](https://www.codeweavers.com/crossover)**, who do much of Wine's work on the Mac and publish the CrossOver source the engine is built from.
- **[Apple](https://developer.apple.com/games/game-porting-toolkit/)**, for D3DMetal and the Game Porting Toolkit, Rosetta, Metal and MetalFX.
- **[Gcenx](https://github.com/Gcenx)**, whose macOS builds of Wine and packages of the Game Porting Toolkit the engine's libraries come from.
- **[Valve](https://store.steampowered.com)**, for Steam, and for showing with Proton that this could be done well.
- **[MoltenVK](https://github.com/KhronosGroup/MoltenVK)** and the Khronos Group, for Vulkan on Metal. It is one of the engine's libraries, for the few games that draw with Vulkan.
- The authors of FreeType, SDL, GnuTLS, FAudio, vkd3d and the other libraries inside the engine, each named with its license in the [third-party notices](Sources/Port/Licenses/Third-Party%20Notices.txt).

If your work is in Port and isn't named here, that's a mistake: please open an issue and it will be fixed.

## License

Port is open source, under the [GNU Affero General Public License, version 3](LICENSE). You may use it, change it and
share it; if you share a changed version, or run one as a service, you must publish your changes under the same
license. The changes to Wine in `engine/patches` are [LGPL 2.1 or later](engine/patches/LICENSE), as Wine is.

Two things the license doesn't cover: the name "Port" and its icon, which a changed version should replace with its
own; and D3DMetal inside the released app, which is Apple's and may only be passed on non-commercially, under
[Apple's license](Sources/Port/Licenses/Apple%20Game%20Porting%20Toolkit%20License.pdf).

AI was used in making Port. It is free, and isn't made or endorsed by Valve, Apple, CodeWeavers or the Wine project.
