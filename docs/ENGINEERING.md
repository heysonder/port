# How Port works

A Windows game expects three things a Mac doesn't have: Windows, an Intel processor and Direct3D. Port puts a
translator in front of each. This page goes through the layers one at a time, from the game down to the Mac, and then
through the app that runs them. Every change Port makes to Wine is in [PATCHES.md](PATCHES.md); building and releasing
is in [RELEASING.md](RELEASING.md).

There are two engines. Sections 1 to 5 describe Iridium 26, which runs through Rosetta and is the one for macOS before
27.3. On macOS 27.3 and later a first setup recommends [Iridium 27](#iridium-27), which has the same layers built for
Apple silicon and needs no Rosetta.

```
  Port (the app)  ── starts ──▶  the game, and Steam for Windows   ┐
                                 Wine        Windows  → macOS      ├─ Intel code, translated by Rosetta
                                 D3DMetal    Direct3D → Metal      ┘
                                 macOS and Metal
                                 Apple silicon
```

## 1. The game, and Steam

Nothing about the game is changed. Port downloads the same files a PC gets, through the real Steam for Windows, and
runs the game's own `.exe`. Steam is there because games expect it: it checks that you own the game, keeps it up to
date, and answers the game's questions about friends, achievements and cloud saves.

Steam is two kinds of program. `steam.exe` does the work, and `steamwebhelper.exe`, a copy of Chromium, draws every
window Steam has. Port keeps both out of sight unless you ask for Steam's window.

## 2. Wine: Windows, without Windows

Wine is not an emulator. A Windows program is a file of Intel instructions that, every so often, asks Windows for
something: open this file, make a window, play this sound. Wine loads the program into memory as Windows would and
answers those requests itself.

- **Two halves.** Each Windows library in Wine (`kernel32.dll`, `user32.dll`, hundreds more) has a Windows half that
  the game calls, and a Unix half that does the work with macOS. `ntdll` sits at the bottom and is the door between
  the two.
- **The loader.** `wine` is the Mac program that starts first, sets up memory the way Windows lays it out, and hands
  over to the game. Every Windows program is one Mac process running this loader.
- **`wineserver`.** One background process plays the part of the Windows kernel for everything the programs share:
  which windows exist, who holds which lock, the registry. Locks between threads are the busiest of these, so the
  engine uses msync, CrossOver's way of doing them with macOS's own primitives instead of asking the server each time.
- **The Mac driver.** `winemac.drv` turns Windows windows into Mac windows and Mac mouse and keyboard events into
  Windows ones. `winecoreaudio.drv` does the same for sound. Most of Port's patches are in these two, because this is
  where a game feels like a Mac app or doesn't: the Dock icon, Command-Q, full screen, the mouse.
- **The cellar.** Wine keeps a folder that stands in for the Windows disk: a `drive_c` with `Program Files` and
  `windows`, and the registry as text files. Port's is `Cellar/`, and Steam and every game are installed inside it.
- **32-bit programs.** macOS runs no 32-bit code. Wine's WoW64 mode runs a 32-bit Windows program inside a 64-bit
  process, which is how Steam's 32-bit parts work.

The engine's Wine is version 11.0, from the source CodeWeavers publishes for CrossOver 26.3. Theirs is the Wine with
the Mac fixes Steam needs.

## 3. D3DMetal: Direct3D into Metal

A game draws by calling Direct3D, Microsoft's graphics interface. A Mac's graphics chip is driven through Metal,
Apple's. D3DMetal, from Apple's Game Porting Toolkit, sits between them.

- **How it gets in.** D3DMetal ships its own `d3d11.dll`, `d3d12.dll` and `dxgi.dll`. Port points `WINEDLLPATH` at them
  and patch 0002 makes Wine look there first, so a game that loads Direct3D gets Apple's instead of Wine's. The DLLs
  are thin: the work is done by a Mac library behind them.
- **Drawing.** Each Direct3D call (make this texture, draw these triangles with that shader) becomes the matching
  Metal call. The game still thinks it is talking to an NVIDIA card on Windows; patches 0020, 0022 and 0023 are about
  making those answers consistent.
- **Shaders.** A game's shaders arrive compiled for Direct3D. The first time each one is used it is converted to a
  Metal shader and compiled for the Mac's GPU, and macOS keeps the result. That is why a game can hitch the first time
  something new appears on screen and not the second.
- **MetalFX.** For games Port has tried it with, D3DMetal offers the game DLSS and runs it on MetalFX: the game draws
  fewer pixels and the Mac fills in the rest.
- **What it doesn't do.** Direct2D, which some launchers draw with (patch 0006 sends those to Wine's own Direct3D), and
  Vulkan, which goes through MoltenVK instead.

D3DMetal is Apple's, included unmodified under Apple's license. Port doesn't change it; where it falls short, the
patches work around it from Wine's side.

## 4. Rosetta: Intel into Apple silicon

The game is Intel code, so everything loaded into its process has to be Intel code too. The engine's Wine and D3DMetal
are therefore Intel builds, and the whole process runs under Rosetta, macOS's translator.

Rosetta translates a program's instructions into Apple silicon instructions: ahead of time for what is on disk, and on
the spot for code a program writes while it runs. The translated code runs directly on the processor. The cost is in
the translating and in some instructions that have no cheap equivalent; the graphics work, which is most of a game's
load, is done by the GPU and isn't affected.

Apple is winding Rosetta down after macOS 27. First-time setup installs it if the Mac doesn't have it.

## 5. macOS and the Mac

Below that it is an ordinary Mac program: Metal draws the frames, Core Audio plays the sound, the Game Controller
framework reads the mouse (patch 0025) and controllers. To macOS the game is a process called by the game's name, with
its own Dock icon, in a full-screen space if it fills the screen.

## 6. Port, the app

The app is Swift and SwiftUI, and is the only part most people see.

- **First-time setup** (`Setup`). Installs Rosetta if needed, unpacks the engine that ships inside the app, creates the
  cellar, applies a few registry settings, then runs Steam's installer and its first update with every window hidden.
  A step whose result is already on disk is skipped, so a failed setup picks up where it stopped.
  A see-through sheet of slow colours blurs the rest of the screen meanwhile, with quiet music (`SetupStage`), only while Port is in front.
  A first setup has the same pages for either engine. The longer story of Iridium 27 (`IridiumSetupView`) is only for moving to it from Iridium 26.
- **Starting things** (`Engine`, `Steam`). Everything is started the same way: the engine's `wine` with an environment
  that names the cellar, turns on msync, and points at D3DMetal. A game is started by asking Steam for it:
  `steam.exe -silent -applaunch <app id>`.
- **Finished downloads** (`DownloadNotice`, `DownloadSound`). Port plays its own sound and shows its own notification.
  Steam's own can't be turned off alone, and changing Steam's files is not allowed by its agreement, so Port doesn't.
- **The library** (`Library`, `Catalog`). Port reads Steam's own files in the cellar to know what is installed and
  what the account owns. It never asks for your password; you sign in on Steam's window.
- **Installing** (`Cellar.requestInstall`). See below: Port leaves Steam a note and Steam does the download.
- **The pages** (`Store`, `News`, `Achievements`, `Artwork`). Descriptions, pictures and news come from Steam's public
  store pages; achievements and play time from Steam's files.
- **Mods** (`Mods`, `ModRules`). A game Port has rules for has a Mods entry on its page, and takes mods dropped there.
  Each game's rules are a type of their own, listed in `ModGames`; Deadlock's (`DeadlockMods`) copies `.vpk` files into
  `game/citadel/addons` and lists that folder in `gameinfo.gi` with lines marked as Port's (`GameInfo`). An update of
  the game can undo that, so Port looks again whenever it looks at the library. Games whose mods are loose files share
  `PlacedMods`, with a `ModLayout` each for where files go; it keeps a list in `port-mods.json` in the game's folder,
  never replaces a file that is there, and refuses mods that need a loader (SKSE, UE4SS and so on). Nothing in a
  download is ever run.
  GameBanana's 1-Click Install button opens a link meant for the game's mod manager, which Port answers to (`ModLink`).
- **Updates** (`Updater`). Port asks GitHub for the latest release and checks its signature before installing it.

## 7. The add-on beside each game

`engine/companion` builds a small library that is loaded into each game's process as it starts
(`DYLD_INSERT_LIBRARIES`). It changes nothing in the engine. It gives the game the identity the Games app knows it by,
gives the Dock the icon Port made, hides the windows of what Port runs by itself during setup, and keeps the freeze
log: while frames keep coming it only notes the time of each; when none comes for a while it writes down what each
thread was doing. The play rating on a game's page comes from those frame times: the average, and the slowest
hundredth, which is what makes a high average feel uneven.

## Iridium 27

The engine a first setup recommends on macOS 27.3 and later (`EngineKind.recommended`); a Mac set up with Iridium 26 keeps
it until its owner moves, in Settings > Advanced > Engine. It is upstream Wine 12 built for Apple silicon, Apple's D3DMetal 4
and Apple's own translator for Intel code (CrossArchitecture; FEX for 32-bit programs), with no Rosetta. It is built
in `engine/work/native` (`port-patches/PORTING.md` there says which of Port's patches it carries), and Port downloads
it from a release of its own (`Iridium27Download`). `EngineKind` is the switch; everything in `Paths` follows the engine in use.

- **Its own folders.** `Iridium 27/` and `Cellar 27/` beside the others. Iridium 26's engine and cellar are never
  opened by it: a cellar a newer Wine has updated may not go back, and logins and saves live there. Port changes
  engine only while nothing runs; a game that is open keeps the old one until Steam stops.
- **First use** is Port's setup with a story in front of it (`IridiumSetupView`): download the engine (`iridium27.url`;
  `scripts/dev/iridium27.sh pack` makes the archive, about 216 MB), make the cellar, install Steam, bring along the
  games Iridium 26 has installed as APFS clones (instant, no extra room, Iridium 26's copy only read), update Steam.
  Signing in to Steam is the person's, as on first run. `scripts/dev/iridium27.sh install` puts a build in place
  directly, skipping the download.
- **D3DMetal in a folder of its own.** From 27.2, `lib/d3dmetal` (on `WINEDLLPATH`, searched first), as Iridium 26
  keeps it. The programs `PORT_WINE_DIRECT3D_FOR` names skip it and get Wine's own Direct3D: Rockstar's launcher
  draws with Direct2D, which D3DMetal has no device for. Wine 12 offers Direct2D's feature level 10 on macOS's OpenGL
  4.1 only with engine patch 0132, which leaves out two extensions Apple's OpenGL lacks, as CrossOver does. In 27.1
  D3DMetal was copied over Wine's own, and the launcher stopped at "Initializing group 1".
- **Updates.** An installed Iridium 27 older than the one Port names (`Iridium27Download`) is downloaded again in the
  background (`Cellar.fetchNewerIridium27`) into `Iridium 27.update`, and takes the old one's place before Steam next
  starts (`Cellar.replaceOlderIridium27`). While Steam still runs on the old one, a button over the status pill
  restarts it (`AppModel.finishEngineUpdate`), unless a game is open. A development engine ("27 dev") is left alone.
- **What differs** (`Engine.environment27`): no WINEDLLPATH (D3DMetal 4 is installed as Wine's own DLLs), the
  translators chosen in the registry, `USER=port` so that the Windows user is "port" as on Iridium 26, Steam's
  browser helper drawn in software, Steam started without `-silent` (Wine 12's silent Steam never starts the game).
  Not there yet: Classic's window files. The add-on hides
  windows and gives Steam and games Port's icons in the Dock (chosen by the name the engine tells LaunchServices,
  `startIconByName`), but has no identity, play rating or freeze log for games, since those look for Iridium 26's
  Dock-named loaders. Its games stay out of the Games app, and the icons are the ones made for Iridium 26's games.
- **Moving is one way, with a backup.** Settings > Advanced > "Move to Iridium 27…" opens the intro; its setup ends
  with `Cellar.moveFromIridium26`: installed games (also ones waiting for an update) as APFS clones, Steam's
  `userdata` and cached pictures, the remembered sign-in (`config/loginusers.vdf`, `config/config.vdf`, the user's
  `AppData/Local/Steam/local.vdf`, `AutoLoginUser` and `MachineGuid`), and the Windows user's saves (Documents, Saved
  Games, the game folders in AppData; not Windows' or Steam's own). Iridium 26's folders are only read and stay as
  they were: the backup. Nothing is synced afterwards. The sign-in carries over because Iridium 27's crypt32 has
  Iridium 26's fallback for data protected under the old user name "crossover" (engine patch 0126).
- **Going back** ("Go Back to Iridium 26…", `IridiumFarewellView`) returns to the backup as it was on the day of the
  move, and can remove Iridium 27's two folders. "Remove Iridium 26 Backup…" deletes the `Iridium` and `Cellar`
  folders, only from Iridium 27 and while nothing runs; the size it shows leaves out the games Iridium 27 shares as
  clones. A cellar moved by an older Port (`.port-games-brought`, games only) counts as moved and isn't moved again.
- `PORT_IRIDIUM=27` starts a copy of Port on it whatever the setting says; with `PORT_HOME` and `--setup` that
  rehearses its whole setup in another folder.

## Other stores

Steam is the store Port is made around. Others are optional: `GameStore` is all the app knows of one, `Stores` holds the
connected ones, and Settings > Accounts connects them. Without any, `Settings/Stores.json` isn't there, and looking for it
once is all that happens.

- **Numbers.** Everything kept about a game goes by its number, so a store that names its games in letters gets a range
  of numbers of its own (`StoreKind`, `StoreNumbers`). Whatever asks Steam about a number checks first whose it is.
- **Playing.** `GameStore.launch` says which program to start and with what; `Engine.start` starts it with the same
  environment Steam gets, in the same session. Steam doesn't have to run. `PlayLog` keeps the time played.
- **Epic Games** (`Epic/`) is done by [Legendary](https://github.com/derrod/legendary), a separate program that is
  downloaded on connecting, checked against a SHA-256 in `EpicProgram`, and removed on disconnecting. Everything is in
  Port's `Epic/` folder. Its games are under `Epic/Games/steamapps/common`, because the engine and the add-on know a
  game by that path. Both engines use the same copy; saves are in each engine's own cellar. Epic's cloud saves aren't
  synced, and a game's prerequisites aren't installed.
- **Battle.net** (`BattleNet/`) has no way around Blizzard's own launcher, so that is installed in the cellar of the
  engine in use and runs beside Steam. See below.
- **A store with a launcher** says so with `GameStore.program` (`StoreProgram`: how to tell its processes, and when it
  can be asked for a game), `opening()` and `removal(of:)`. Everything else follows from that in the app: the pill, the
  "Open" buttons, starting the launcher before a game, and a longer wait. Stores without one leave all of it out.
- **To add one:** a case in `StoreKind`, a class for `GameStore` in a folder of its own, and a line in `Stores.make`.

`Port --epic` tries the parts that need no account. `PORT_SNAPSHOT_STORE=1` with `--snapshot --demo` shows the window with
a made-up second store, and `PORT_SNAPSHOT_STORE=launcher` a third with a launcher.

### Battle.net

**Tried on Iridium 27 with patches 0141 to 0143, without an account:** the installer runs to its end, Agent starts, and
Battle.net 2.54 has drawn its sign-in page. About one start in five the page keeps loading for ever (see below). Signing
in, installing a game and playing one are untried, and so is all of it on Iridium 26.

- **Installer:** `https://downloader.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe`, always the
  newest, so there is no checksum. It is run with `--lang` and `--installpath`, as winget does. It opens Battle.net when
  it is done; Port closes that one and starts its own, since signing in to the first is known to go wrong (Lutris).
- **Library:** `ProgramData/Battle.net/Agent/product.db`, a Protocol Buffers file: installs are field 1, each with uid 1,
  product code 2, settings 3 (install path 1) and state 4 (base state 1: installed 1, playable 2, version 7; update
  progress 4: total 4, remaining 5). Games that are owned but not installed can't be listed without Blizzard's private API.
- **Playing:** Battle.net has to be up first; asked too early it forgets the game. Then `Battle.net.exe
  --exec="launch <code>"`. The codes (`BattleNetProduct`) aren't published; they are those Lutris, Playnite and
  bnetlauncher use. A game without one is shown in Battle.net, and Play is pressed there. StarCraft II
  (`SC2Switcher.exe`) and some older games can start without Battle.net; Port doesn't do that.
- **Its window stays visible.** Steam's is kept back by the add-on (`hide.m`), which knows only Steam. Hiding it from
  outside would also hide its questions.
- **Known by folder:** Battle.net's games aren't under `steamapps\common`, which is how the engine and the add-on know a
  game. So they have no icon of their own in the Dock, no play rating, freeze log or MetalFX, and aren't in the Games app.
  Choosing `C:\Battle.net Games\steamapps\common` as the install folder in Battle.net should bring those back.
- Each engine has its own Battle.net and games. Moving to Iridium 27 doesn't bring them along, and when Port restarts
  Steam for a download or a changed setting, Battle.net closes with it.
- **Can't run:** Call of Duty (HQ), Modern Warfare II and Vanguard, which Activision lists as needing Ricochet's kernel
  driver. The older ones on Battle.net aren't on that list; that they may not run is assumed.

What it needs from Wine:

| | Iridium 26 (CrossOver 26.3 source) | Iridium 27 (Wine 12.0-rc3) |
|---|---|---|
| Agent.exe wants its folders owned by Administrators, with full access (CodeWeavers' hack 23881, `dlls/advapi32/security.c`) | there | patch 0141 |
| The launcher's Chromium checks that written copy-on-write pages change to read/write, and stops with a breakpoint in libcef.dll if not (Wine bug 29384; hack 22996, `WINE_SIMULATE_WRITECOPY=1`, `dlls/ntdll/unix/loader.c` and `virtual.c`) | there | patch 0142 |
| Diablo IV wants the GPU's LUID to be the same in setupapi and D3DMetal's dxgi (hack 23560, `dlls/setupapi/devinst.c`) | there | patch 0143 |
| `FindNextFileNameW` (Diablo IV) and the invalid `gsbase` fix (Diablo II: Resurrected) | there | there |

Those for Iridium 27 are patches 0141 to 0143, which no released engine has yet. The second is needed: without the
variable every page of the launcher ends with 0x80000003 and is started again, for ever. Whether the first and third are
needed hasn't been tried.

On Iridium 27 the launcher also needs `vulkan-1=n,b`: it draws in software through SwiftShader and a Vulkan loader it
ships, and Wine's loader crashes in `vkCreateBuffer`. With `--disable-gpu`
alone the page loaded but the window could stay blank, most likely because the separate drawing process gives up on
OpenGL and Vulkan and never shows its picture. Port passes `--in-process-gpu --disable-gpu --disable-gpu-compositing
--disable-software-rasterizer`.

The page also froze, in about half the starts, before it was done or seconds after. The network wasn't it: in
Chromium's own log every request had finished. A drawing thread slept on a lock that was free, and its entry was already
off the queue: whoever woke it had tried. FEX takes its locks through the 64-bit ntdll, the program through the
32-bit one, and both sleep on the thread's one alert, so FEX could use up the program's. Patch 0144 has the 64-bit copy
give it back. With it, 21 of 21 starts watched to the end loaded and still answered half a minute later; without
it 6 of 12 did, on the same switches. It isn't about Battle.net: any 32-bit program on Iridium 27 can lose a wake-up this way.

Signing in with Google or another account happens in the Mac's browser. Blizzard's last page there
(`account.battle.net/login/flow/end`) sends the result to a server inside the launcher, at
`http://127.0.0.1:22885/login-callback/<id>`; no link scheme is involved, so there is nothing for Port to register.
WebKit blocks that request from a secure page (bug 171934): tried from that page in a WKWebView, it never left, while the
same request from an http page arrived. So with Safari as the browser it never finishes, as with Blizzard's own Mac app,
and the page still says "You can now return". Its second try, `https://localbattle.net`, fails too by reports on
Blizzard's forum. With only Safari on the Mac, the sign-in sheet says to use email and password. Epic's sign-in stays inside Port's own web view and has no such step.

Wine opens a link with the first program of a list that it finds, and `xdg-open` comes first. When the default browser
is Safari and another one is installed, Battle.net alone gets a folder on its PATH with an `xdg-open` that sends Blizzard's
sign-in to that browser and everything else to the default one (`BattleNetLinks`). No registry, and nothing of the Mac's
settings. Tried up to there: the Google button hands it `https://account.battle.net/login/flow/start`. In Zen (Firefox)
the last page's request reached a listener once local network access was allowed; by default Zen asks for that, and
the page gives up on its first try after 2.5 seconds, so a second go can be needed. A whole sign-in is untried.

The sheet closes by itself when the launcher's log (`AppData/Local/Battle.net/Logs`) says "Logged into Battle.net
successfully", or 20 seconds after "login complete, beginning connection" (`BattleNetProgress`). Both texts come from
the launcher's own files; neither has been seen in a real log yet. When the first page gets stuck, the sheet opens Battle.net again by itself, up to
twice, and then shows "Restart Battle.net".

`Port --battlenet` tries the parts that need neither an account nor the launcher, and `install`, `open`,
`status` and `stop` do the real thing in a separate PORT_HOME. `scripts/try-launchers.sh` opens a copy of Port that has a
folder, engine, cellar and settings of its own.

## Where things are

```
Sources/Port/
  main.swift            the app's window, plus two developer entry points (--snapshot, --setup)
  App/                  AppModel (state and actions), Settings
  Engine/               running Wine, first-run setup, registry settings, cellar housekeeping
  Mods/                 adding mods to games, with rules for each game
  Stores/               what a store besides Steam has to do, and what appears once one is connected
  Epic/                 Epic Games
  BattleNet/            Battle.net
  Steam/                talking to Steam, reading its library, poster art, store search
  Views/                the window: library, setup, settings and install popovers
  Support/              file locations, running other programs
  Dev/                  rendering the window to an image, rehearsing setup without a window
engine/
  build.sh              builds the engine from source (about ten minutes)
  pack.sh               slims a Wine install down to what ships
  patches/              Port's changes to CrossOver's Wine
  check.sh              looks for newer versions of what the engine is made from, and tries the patches on them
  hide-paths.py         takes the name of the build folder out of a release
  companion/            loaded beside each game: its identity in macOS, its play rating and the freeze log
docs/                   this page, PATCHES.md (every engine patch) and RELEASING.md
Port.xcodeproj/         the app target; its settings, Info.plist and entitlements live in Resources/
scripts/
  release.sh            makes the files for a GitHub release, and signs the update
  stage-engine.sh       copies the installed engine as it goes into a release
  update-key.swift      makes and uses the key updates are signed with
  build.sh              builds Port.app from the project without opening Xcode (--install, --with-engine)
  icons.sh              builds the app icons from Resources/icon-options
  package.sh            wraps an app in Port.dmg
  dev/                  measuring and driving a running game (see below)
```

Everything Port stores is in `~/Library/Application Support/Port`: `Iridium/` (the engine: Wine and D3DMetal),
`Cellar/` (the Windows environment, with Steam and the games), `Settings/`, `Artwork/` and `Logs/`. A folder from
Port 1.2 or earlier (`Engine/`, `Cache/`, `Icons/`, `Sessions/`, loose settings files) is renamed into this the first
time a newer Port opens with nothing running (`FolderLayout`). What Port keeps anywhere else is listed in
`Uninstall`, which Settings > Advanced > Uninstall Port removes along with the folder.

With "Show games in the Games app" on, each installed game also gets a small app in `~/Applications/Port Games`
(`GameShortcuts`), which is what the Games app and Spotlight list. `GameIcon` gives its icon depth: the Windows icon is taken apart into layers, stacked with shadows and lit edges. On a Mac with Xcode, `IconComposer` has those layers compiled into a true layered icon instead, which follows the icon style in System Settings. `IconStore`
keeps a picture of each, as macOS draws it in that style, for Port's own lists and for the Dock while a game runs
(`engine/companion/icon.m`). It opens `sh.cmf.port://play/<app id>`, and Port
starts the game. Port changes and removes only the apps it made there.

Installing a game the account already has never shows Steam. `Catalog` reads the owned games from Steam's cache
(`appcache/packageinfo.vdf` and `appinfo/`), and `Cellar.requestInstall` leaves Steam an `appmanifest` marked as
needing an update. Steam reads those only as it starts, so Port restarts it, once no game is open. A free game the
account doesn't have yet is added first, by starting Steam with `-silent +app_license_request <app ID>`; one that has to
be bought opens the store in the browser.

A game's page can write a report that it didn't work (`ProblemReport`): the game, what went wrong, the versions of Port,
the engine and macOS, the Mac's chip and memory, and a note if the player adds one. The panel shows all of it and copies
it. Port sends nothing.

## Developer tools

`scripts/dev/` measures and drives a running game. They need the screen unlocked and the display awake, because
macOS presents no frames otherwise.

- `measure.sh` reports the running game's renderer, GPU load and per-thread CPU load.
- `fps.sh <pid>` turns the Metal HUD's logged frame times into frame-rate statistics.
- `bench-game.sh <label> <width> <height>` runs a scripted in-game benchmark on Fears to Fathom - Home Alone
  (Steam app 1671340). It clicks through the game's menus from inside Wine, since macOS blocks synthetic clicks.
- `launch-test.sh <app id> <exe> <launches>` opens and closes a game over and over and records any launch that hangs
  before its window appears. It waits for the Mac to be idle and stops when someone touches it.
- `mods-test.sh <Port> <gameinfo.gi> <edited gameinfo.gi>` tries adding, turning off and removing Deadlock mods in a made-up
  game folder.
- `menu-test.sh <app id> <exe> <seconds to load> <key> <presses>` opens and closes a game's menu and reports how evenly
  the frames around each press were drawn.
