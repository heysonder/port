# Building the engine without Rosetta

The scripts that first put an engine together without Rosetta: Wine for Apple silicon, with only the game's own code
translated. It ran Steam and Deadlock for the first time on 16 December 2026, on Wine 11.23, with the pieces in the
table below.

Iridium 27 came from this and is now Wine 12 with [`../patches-27`](../patches-27), whose README says how it is built.
It still uses `build.sh` here for FEX, `assemble.sh` for FEX's Unix helper, and `loader.entitlements`.

| Piece | Version | What it does |
|---|---|---|
| Wine | 11.23 from WineHQ, plus `patches/` | Windows, as an Apple silicon program |
| FEX | 2610, plus Highball's patches | Translates the game's Intel code |
| DXMT | 0.81 | Direct3D 10 and 11 to Metal, DLSS to MetalFX |
| `shims/nvapi64.c` | ours | The NvAPI calls DXMT leaves out |

Everything is built and run in `../work/native`, which is not in git; these are the scripts and changes it was made with.
`patches/port-native-wine-11.23.patch` holds Highball's arm64 patches 0025, 0026, 0030, 0033, 0035, 0042, 0059, 0062,
0064 and 0066 (LGPL, github.com/gauthierpiarrette/highball-engine) and Port's own 0019, 0021 and 0023 fitted to 11.23.

macOS only starts the loader when it is signed with `com.apple.developer.cross-architecture-support` and a provisioning
profile for it. The one in use is for app ID `sh.cmf.port.wine`, for this Mac only, until 17 December 2027.

Known so far: Deadlock at about 99 fps where the usual engine has 111 with DLSS; DLSS not offered yet; more hitches the
first time something happens, because FEX is slow at code it has not seen. Direct3D 12 games do not run.
