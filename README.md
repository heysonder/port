<p align="center">
  <img src="Sources/Port/Icons/icon-wine-porthole.png" width="160" alt="Port's icon">
</p>

<h1 align="center">Port</h1>

<p align="center"><b>Play Windows Steam games on your Mac</b></p>

<p align="center">
  <a href="https://github.com/heysonder/port/releases/latest/download/Port.dmg"><b>Download Port</b></a>
  &nbsp;·&nbsp;
  <a href="#features">Features</a>
  &nbsp;·&nbsp;
  <a href="#screenshots">Screenshots</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/heysonder/port/releases">Releases</a>
</p>

## Overview

Port is a Mac app for the Windows games in your Steam library. Sign in, pick a game and press Play. There's no
Windows to install, and Steam stays out of sight.

![Port's Home page](docs/images/home.png)

> [!NOTE]
> Port is in beta. Some games won't start, and an update may break one that worked. If that happens, please
> [open an issue](https://github.com/heysonder/port/issues).

## Features

- **Your Steam library,** with a page for every game
- **One-click installs,** with Steam out of sight
- **Achievements, play time and news** for each game
- **Ratings from your own Mac:** how well each game ran, on its page
- **MetalFX** in supported games
- **Raw mouse input**
- **Private:** no accounts and no tracking. You sign in on Steam's own window, so Port never sees your password

## Screenshots

| | |
|---|---|
| <img src="docs/images/gta.png" width="400" alt="GTA V's page"><br>GTA V's page | <img src="docs/images/deadlock.png" width="400" alt="Deadlock's page"><br>Deadlock's page |

## Install

You need a Mac with Apple silicon, macOS 14 or later, and about 3 GB plus room for your games.

1. [Download Port](https://github.com/heysonder/port/releases/latest/download/Port.dmg) and drag it into Applications.
2. Open it and click **Set Up**.
3. Sign in to Steam and play.

Port sets up everything else, and tells you when there's a new version.

## What doesn't work

- GTA Online, and games with kernel-level anti-cheat, such as Valorant and Fortnite
- Some other games: this isn't something Valve supports

## How it works

![What happens when you press Play: Port starts your game, and Iridium 27 turns its Intel code, its Windows calls and its Direct3D drawing into what your Mac understands](docs/images/how-it-works.png)

**Port** is the Mac app you open: your library, installs and settings. **Iridium** is its engine, which does the
translating. Port installs it the first time and keeps it up to date.

The game thinks it is on a Windows PC. **Wine** answers what it asks of Windows, Apple's **D3DMetal** answers what it
asks of Direct3D, and Apple's **CrossArchitecture** rewrites the game's Intel code for your Mac's chip while it runs.
Windows is never installed.

**Which Iridium you get** depends on your Mac. On macOS 27.3 or later, Port recommends Iridium 27, which is built for
Apple silicon. On older versions it uses Iridium 26, which runs through Rosetta. You can pick 26 on a newer Mac too, if
a game won't start on 27.

- **[How each layer works](docs/ENGINEERING.md)**: the game, Wine, D3DMetal, the translator and the app, one at a time.
- **[The engine's patches](docs/PATCHES.md)**: all 38 changes Port makes to Wine, and why. Wine doesn't accept
  AI-written code, so Port reports what it finds upstream instead of sending patches.
- **[Building and releasing](docs/RELEASING.md)**

## Credits

Made by Chase. AI was used in making Port.

Port is a small layer on a great deal of other people's work. Thank you to:

- **[The Wine project](https://www.winehq.org)**, for thirty years of making Windows programs run elsewhere. Port is mostly Wine.
- **[CodeWeavers](https://www.codeweavers.com/crossover)**, who do much of Wine's work on the Mac and publish the CrossOver source the engine is built from.
- **[Apple](https://developer.apple.com/games/game-porting-toolkit/)**, for D3DMetal and the Game Porting Toolkit, Rosetta, Metal and MetalFX.
- **[Gcenx](https://github.com/Gcenx)**, whose macOS builds of Wine and packages of the Game Porting Toolkit the engine's libraries come from.
- **[Valve](https://store.steampowered.com)**, for Steam, and for showing with Proton that this could be done well.
- **[MoltenVK](https://github.com/KhronosGroup/MoltenVK)** and the Khronos Group, for Vulkan on Metal. It is one of the engine's libraries, for the few games that draw with Vulkan.
- **[Alexander Holm](https://archive.org/details/SalamanderGrandPianoV3)**, whose Salamander Grand Piano recordings one of the download sounds and the piano in the setup music are made from.
- The authors of FreeType, SDL, GnuTLS, FAudio, vkd3d and the other libraries inside the engine, each named with its license in the [third-party notices](Sources/Port/Licenses/Third-Party%20Notices.txt).

If your work is in Port and isn't named here, that's a mistake: please open an issue and it will be fixed.

## License

Port is open source, under the [GNU Affero General Public License, version 3](LICENSE). You may use it, change it and
share it; if you share a changed version, or run one as a service, you must publish your changes under the same
license. The changes to Wine in `engine/patches` are [LGPL 2.1 or later](engine/patches/LICENSE), as Wine is.

Two things the license doesn't cover: the name "Port" and its icon, which a changed version should replace with its
own; and D3DMetal inside the released app, which is Apple's and may only be passed on non-commercially, under
[Apple's license](Sources/Port/Licenses/Apple%20Game%20Porting%20Toolkit%20License.pdf).

Port is free, and isn't made or endorsed by Valve, Apple, CodeWeavers or the Wine project.
