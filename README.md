# Port

Windows Steam games on a Mac. Port is a small SwiftUI app around a Wine engine: it sets up a private Windows
environment, installs Steam into it, and shows the installed games as a poster grid. Click a poster to play.

## Layout

```
Sources/Port/
  main.swift            the app's window, plus two developer entry points (--snapshot, --setup)
  App/                  AppModel (state and actions), Settings
  Engine/               running Wine, first-run setup, registry settings, cellar housekeeping
  Steam/                talking to Steam, reading its library, poster art, store search
  Views/                the window: library, setup, settings and install popovers
  Support/              file locations, running other programs
  Dev/                  rendering the window to an image, rehearsing setup without a window
engine/
  build.sh              builds the engine from source (about ten minutes)
  pack.sh               slims a Wine install down to what ships
  patches/              Port's changes to CrossOver's Wine
Port.xcodeproj/         the app target; its settings, Info.plist and entitlements live in Resources/
scripts/
  build.sh              builds Port.app from the project without opening Xcode (--install, --with-engine)
  package.sh            wraps an app in Port.dmg
  make-icon.swift       draws the app icon
  dev/                  measuring and driving a running game (see below)
```

Everything Port stores is in `~/Library/Application Support/Port`: `Engine/` (Wine and D3DMetal), `Cellar/`
(the Windows environment, with Steam and the games), `Cache/`, `Logs/` and `Settings.json`.

With "Show games in the Games app" on, each installed game also gets a small app in `~/Applications/Port Games`
(`GameShortcuts`), which is what the Games app and Spotlight list. It opens `sh.cmf.port://play/<app id>`, and Port
starts the game. Port changes and removes only the apps it made there.

Installing a game the account already has never shows Steam. `Catalog` reads the owned games from Steam's cache
(`appcache/packageinfo.vdf` and `appinfo/`), and `Cellar.requestInstall` leaves Steam an `appmanifest` marked as
needing an update. Steam reads those only as it starts, so Port restarts it, once no game is open. A free game the
account doesn't have yet is added first, by starting Steam with `-silent +app_license_request <app ID>`; one that has to
be bought opens the store in the browser.

## Building

Open `Port.xcodeproj` and run, or from a terminal:

```
scripts/build.sh --install     # Port.app into /Applications, signed ad hoc; uses the engine already installed
engine/build.sh                # build and install the engine from source
```

The project picks up every file under `Sources/Port` automatically. Its last build phase, "Pack the Engine",
puts the installed engine inside the app when archiving, so the app can set itself up on another Mac.

### A release other people can open

1. In Xcode, select the Port target, open Signing & Capabilities, and choose your team.
2. Product > Archive.
3. In the Organizer: Distribute App > Direct Distribution. Xcode signs with your Developer ID, has Apple
   notarize it, and staples the result. Export the app when it's ready.
4. `scripts/package.sh path/to/exported/Port.app` wraps it in `build/Port.dmg`.

`scripts/package.sh` with no argument builds an ad hoc signed DMG instead. That one works, but another Mac has
to be told to open it once (System Settings > Privacy & Security > Open Anyway); `Resources/Read Me.txt`, which
goes into the DMG, says so.

To rehearse a clean install without touching the real one:

```
PORT_HOME=/tmp/port-test build/Port.app/Contents/MacOS/Port --setup
```

## The engine

Wine 11.0 from CodeWeavers' published CrossOver 26.3 source, built for Intel and run under Rosetta, with Apple's
D3DMetal (Game Porting Toolkit 3.0) for Direct3D 11 and 12. The patches, and why each exists:

| Patch | Why |
|---|---|
| 0001 kernelbase | Steam's browser helper is started with its sandbox off and software compositing; otherwise its window is black. |
| 0002 ntdll loader | `WINEDLLPATH` is searched before Wine's own folder, so D3DMetal replaces the built-in Direct3D. Every program runs from one loader, so macOS asks about network access once instead of for each program (0018 makes Steam and games the exception). |
| 0003 winecoreaudio | Asking macOS for the microphone no longer waits forever; the loader declares microphone use. Without this a game hangs the first time it opens the mic. |
| 0004 msync | Two leaks of wait-list entries in the sync layer, and the warning that printed on every wait once its pool ran out. |
| 0005 winemac motion blur | Optional motion blur, drawn into each frame just before it is shown. `PORT_MOTION_BLUR=<ms>` turns it on and `PORT_MOTION_BLUR_MODE` picks `blend` (mix each frame with the ones before it) or `flow` (estimate how the picture moved and smear along it). `PORT_MOTION_BLUR_FILE` names a file saying the same (`off`, `blend 32`, `flow 16`) that the engine rereads twice a second, which is how Port's Motion blur setting changes it while a game runs. |
| 0014 DirectX 12 Agility SDK | A game that ships its own DirectX 12 runtime (it exports `D3D12SDKVersion` and `D3D12SDKPath`) gets that folder's `D3D12Core.dll` loaded when `d3d12.dll` loads, as Windows does. D3DMetal's `d3d12.dll` leaves it out, and GTA V Enhanced then stops with `ERR_GFX_D3D_NOD3D12`. |
| 0015 winemac keyboard layout | A program can activate the layout handle `GetKeyboardLayout` gave it. Windows' default handle has the language in both halves (`0x04090409`); the Mac driver listed the same layout as `0x00000409` and refused the first, and GTA V Enhanced retried that forever on its loading screen. |
| 0016 winecoreaudio microphone | Opening a microphone asks macOS's audio service a question it does not answer while a permission prompt is unanswered or the screen is locked, and the program that asked hangs with it: Steam stalled while starting. The driver now asks on a separate thread, waits three seconds at most, and otherwise gives the program a microphone that records silence. A capture stream macOS never feeds also delivers silence instead of nothing. |
| 0017 Direct3D 12 queue stubs | D3DMetal's command queue methods are native macOS code that `VirtualQuery` reports as free memory. Rockstar's Social Club overlay refuses to hook `ExecuteCommandLists` and `Signal` there ("Failed to hook DirectX12 DLL"), its interface never starts, and GTA V Enhanced waits on "Initializing" for ever. Before the overlay's renderer loads, those two table entries are pointed at stubs in Windows memory that jump to the native methods. |
| 0018 Dock | Steam is one Dock icon called Steam, and a game is one called by its name, in the shape of a Mac icon. The Dock labels a program that is not an app with the name of the file it runs from, which was the loader, `wine`. Steam's helper (which owns Steam's windows) and anything under `steamapps/common/<Game>/` now run from a hard link to the loader named `Steam` or `<Game>`, kept in `port-dock-names` in the user's cache folder; the firewall may ask about each of those once. `PORT_NAMED_LOADER_LINKS=1` names every program this way. `steam.exe` shows its windows without a Dock icon, so Steam is not there twice. The helper is in the Dock only while Steam has a window on screen or minimized, so a Steam that Port runs in the background to start a game has no icon at all; macOS will not unhide an app that is out of the Dock for another app, so Port posts the distributed notification `PortShowSteam` and the helper unhides itself. The program's Windows icon is cut to a rounded square; one that is not a full square (Steam's is a disc) is set on a plate in its own colours. |
| 0019 winecoreaudio playback | Sound crackled in Deadlock. A program that queues one 10 ms period at a time had less waiting than the 512 frames macOS took at once, and came up short about 17 times a second. The driver now keeps one more period in hand that the program is not told about, and has macOS take half a period at a time. `steam.log` says `port audio: ran dry` when playback still runs out. Sound played to the default device also follows the Mac when another output is picked; before, it stayed on the old one. |
| 0020 ntdll per-game graphics | `PORT_METALFX_FILE` names a file of Steam install folders, one to a line. A program under `steamapps/common/<folder>` starts with `D3DM_ENABLE_METALFX=1`: D3DMetal shows it an NVIDIA GPU with DLSS and runs DLSS on MetalFX. `PORT_GPU` names the card to show it, the one closest to this Mac's GPU, because games pick their automatic settings by looking the card up and D3DMetal's own answer is an NVIDIA card with an AMD number. Read as each program starts, so Port can change the list without restarting Steam. `PORT_D3DMETAL4` and `PORT_D3DMETAL4_FILE` do the same for a second, newer D3DMetal in `Engine/d3dmetal-4`: listed games load it, everything else passes over it. Port lists the games that have been tried with it (`Game.usesMetalFX`), and their pages carry a MetalFX badge. |
| 0021 winemac Command-Q | Wine quits a program only on Option-Command-Q, by ending it on the spot, and passes plain Command-Q to the program as a key press. Command-Q now asks the window to close, as Alt-F4 does, so a game can save; one whose window is still up five seconds later is ended. Option-Command-Q still ends it at once. |
| 0022 driver version | D3DMetal's NvAPI always answers driver 560.88 or 561.09, from 2024, and Wine's device entry said 35.0.10.1000, which reads as NVIDIA driver 10.00, and its DXGI adapter answers `CheckInterfaceSupport` with -1. Deadlock warns that the driver is out of date. All three now say 999.99, as DXMT does; 616.41, which D3DMetal 4.0 beta 3 answers, was already too old for the game. |
| 0023 Direct3D 9 answers | Source 2 games draw with Direct3D 11 but ask Direct3D 9 two things at startup. Which driver: Wine takes an NVIDIA card it doesn't know for a GeForce 6 and says 307.83, from 2012 (this, not 0022's answers, is the one behind Deadlock's driver warning). And whether a graphics debugger is attached: `D3DPERF_BeginEvent` answered 0, meaning yes, where Windows says -1. The game then ran with "PIX/NSIGHT WAS detected" and created no shaders in the background. (It also does that for an NVIDIA card whose revision is below A1; 0020 gives the revision.) |
| 0024 Steam (Port) | Port's Steam looked the same as Steam for Mac wherever macOS lists programs. It is now named "Steam (Port)" there and has Port's icon in the corner of its own. |
| 0025 winemac raw mouse | Wine passes on the Mac cursor's movement: scaled by the tracking speed, doubled on a Retina screen, and about 120 updates a second however fast the mouse reports. While a game has the mouse to itself (cursor hidden and confined), movement now comes from the Game Controller framework: every report, in the mouse's own counts. Clicks and scrolling then carry no position, which would turn the view. A pointing device that doesn't report that way falls back to the cursor. `PORT_RAW_MOUSE=0` turns it off; `port mouse:` lines in the log count both. |

Three registry settings are applied when the cellar is created (`WindowsSettings.applySteamDefaults`): Windows tray
icons hidden, Steam's GPU web views off, and D3DMetal's stand-in GPU driver DLLs kept away from Steam's helper.

## Developer tools

`scripts/dev/` measures and drives a running game. They need the screen unlocked and the display awake, because
macOS presents no frames otherwise.

- `measure.sh` reports the running game's renderer, GPU load and per-thread CPU load.
- `fps.sh <pid>` turns the Metal HUD's logged frame times into frame-rate statistics.
- `bench-game.sh <label> <width> <height>` runs a scripted in-game benchmark on Fears to Fathom - Home Alone
  (Steam app 1671340). It clicks through the game's menus from inside Wine, since macOS blocks synthetic clicks.
- `launch-test.sh <app id> <exe> <launches>` opens and closes a game over and over and records any launch that hangs
  before its window appears. It waits for the Mac to be idle and stops when someone touches it.
- `menu-test.sh <app id> <exe> <seconds to load> <key> <presses>` opens and closes a game's menu and reports how evenly
  the frames around each press were drawn.

## Limits

- Games with kernel-level anti-cheat (Vanguard, kernel-mode EasyAntiCheat and BattlEye) do not run, and so
  neither does the online side of a game that requires one, such as GTA Online. The anti-cheat's driver needs
  a real Windows kernel and there is none here. An attempt at answering like one (patches 0011 to 0013) was
  taken out in December 2026: it did not get such a game online and was not going to.
- Programs that make system calls directly instead of through ntdll do not work.
- Valve does not support running Steam this way.
- Rosetta is required, and Apple has said it is winding Rosetta down after macOS 27.
