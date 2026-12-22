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

<p align="center">
  <a href="https://www.cmf.sh/port/trailer"><img src="docs/images/trailer.png" alt="Watch Port's trailer"></a>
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

**Iridium** is Port's engine. While you play, it translates the game's Intel code, what it asks of Windows, and what it
draws. Nothing about the game is changed.

On macOS 27.3 or later, Port recommends Iridium 27, built for Apple silicon. Older versions get Iridium 26, which runs
through Rosetta.

More: [how each layer works](docs/ENGINEERING.md) · [the engine's patches](docs/PATCHES.md) · [building and releasing](docs/RELEASING.md)

## Credits

Made by Chase. AI was used in making Port.

Thank you to [Wine](https://www.winehq.org), [CodeWeavers](https://www.codeweavers.com/crossover), [Apple](https://developer.apple.com/games/game-porting-toolkit/), [Gcenx](https://github.com/Gcenx), [Valve](https://store.steampowered.com), [MoltenVK](https://github.com/KhronosGroup/MoltenVK) and [Alexander Holm](https://archive.org/details/SalamanderGrandPianoV3). **[See more](docs/CREDITS.md)**

## License

Free and open source, under the [AGPL 3.0](LICENSE). Apple's parts and Port's name and icon have [their own terms](docs/CREDITS.md#license).

Port isn't made or endorsed by Valve, Apple, CodeWeavers or the Wine project.
