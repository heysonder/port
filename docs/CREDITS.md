# Credits and license

Made by Chase. AI was used in making Port.

## Thank you

Port is a small layer on a great deal of other people's work. Thank you to:

- **[The Wine project](https://www.winehq.org)**, for thirty years of making Windows programs run elsewhere. Port is mostly Wine.
- **[CodeWeavers](https://www.codeweavers.com/crossover)**, who do much of Wine's work on the Mac and publish the CrossOver source the engine is built from.
- **[Apple](https://developer.apple.com/games/game-porting-toolkit/)**, for D3DMetal and the Game Porting Toolkit, Rosetta, Metal and MetalFX.
- **[Gcenx](https://github.com/Gcenx)**, whose macOS builds of Wine and packages of the Game Porting Toolkit the engine's libraries come from.
- **[Valve](https://store.steampowered.com)**, for Steam, and for showing with Proton that this could be done well.
- **[MoltenVK](https://github.com/KhronosGroup/MoltenVK)** and the Khronos Group, for Vulkan on Metal. It is one of the engine's libraries, for the few games that draw with Vulkan.
- **[Alexander Holm](https://archive.org/details/SalamanderGrandPianoV3)**, whose Salamander Grand Piano recordings one of the download sounds and the piano in the setup music are made from.
- **[Legendary](https://github.com/derrod/legendary)** by derrod and its contributors, which signs in to Epic Games and downloads its games. It isn't in the app: Port downloads it, unchanged, when Epic Games is connected.
- The authors of FreeType, SDL, GnuTLS, FAudio, vkd3d and the other libraries inside the engine, each named with its license in the [third-party notices](../Sources/Port/Licenses/Third-Party%20Notices.txt).

If your work is in Port and isn't named here, that's a mistake: please open an issue and it will be fixed.

## License

Port is open source, under the [GNU Affero General Public License, version 3](../LICENSE). You may use it, change it and
share it; if you share a changed version, or run one as a service, you must publish your changes under the same
license. The changes to Wine in `engine/patches` are [LGPL 2.1 or later](../engine/patches/LICENSE), as Wine is.

Two things the license doesn't cover: the name "Port" and its icon, which a changed version should replace with its
own; and D3DMetal inside the released app, which is Apple's and may only be passed on non-commercially, under
[Apple's license](../Sources/Port/Licenses/Apple%20Game%20Porting%20Toolkit%20License.pdf).

Port is free, and isn't made or endorsed by Valve, Epic Games, Blizzard, Apple, CodeWeavers or the Wine project.
