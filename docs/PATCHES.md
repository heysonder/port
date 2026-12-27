# The engine's patches

Port's engine, Iridium, is Wine 11.0 as CodeWeavers publishes it for CrossOver 26.3, with the changes in
[`engine/patches-26`](../engine/patches-26) on top. There are 38 of them, and one more for MoltenVK. This page says what each
one is for. Numbers 0011 to 0013 and 0035 were taken out and are not reused.

The patches are under Wine's license, [LGPL 2.1 or later](../engine/patches-26/LICENSE). `engine/build.sh` applies them in
order, and `engine/check.sh` tries them on newer versions of Wine. `engine/build.sh --fresh` builds from exactly
these; without `--fresh` it builds the source folder it already has, and says so when that no longer matches.

## Giving back

These patches were written with AI. Wine [does not accept AI-written code](https://gitlab.winehq.org/wine/wine/-/wikis/Developer-FAQ),
because nobody can yet say for certain who holds the copyright on it, and Port respects that: none of this will be
sent to Wine as code.

What Port can give back is what it found. So this is the promise:

- Every patch that fixes something wrong in Wine, D3DMetal or MoltenVK, and not just something Port wanted to be
  different, is reported to the project it belongs to: what goes wrong, in which game, and how to see it happen.
- Each report says plainly that the fix here was written with AI, so that a developer who must not read such code
  knows not to open it.
- The **Report to** column below says where each one goes, and gets a link once it is filed.

None have been filed yet. Patches marked with a dash change how Port behaves and have nothing to report.

## Steam

| Patch | What it does, and why | Report to |
|---|---|---|
| **0001** Steam's browser helper starts | Steam's browser helper is started with its sandbox off and software compositing; otherwise its window is black. | Wine, not yet |
| **0007** No tray icons in the menu bar | With Windows tray icons turned off, a program's tray icon no longer reaches the Mac driver, which put it in the menu bar without ever looking at that setting. The program still has its icon; it is just never shown. | Wine, not yet |
| **0024** Steam (Port) | Port's Steam looked the same as Steam for Mac wherever macOS lists programs. It is now named "Steam (Port)" there and has Port's icon in the corner of its own. | — |

## Graphics

| Patch | What it does, and why | Report to |
|---|---|---|
| **0002** D3DMetal first, and one loader | `WINEDLLPATH` is searched before Wine's own folder, so D3DMetal replaces the built-in Direct3D. Every program runs from one loader, so macOS asks about network access once instead of for each program (0018 makes Steam and games the exception). | — |
| **0006** Wine's Direct3D for named programs | `PORT_WINE_DIRECT3D_FOR` is a list of program names (`launcher.exe;socialclubhelper.exe`). A program on it skips D3DMetal and runs on Wine's own Direct3D. Some launchers draw with Direct2D, which D3DMetal has no device for. | — |
| **0010** Linear Vulkan images on MoltenVK | MoltenVK only makes linear-tiled images that are 2D with one level, one layer and one sample, and fails anything else. Windows drivers accept more, and Red Dead Redemption 2 asks for linear 3D and mipmapped images without checking the answer, then crashes on the missing image. Such a request gets an optimal-tiled image instead, which Metal can make. | Wine, not yet |
| **0014** DirectX 12 Agility SDK | A game that ships its own DirectX 12 runtime (it exports `D3D12SDKVersion` and `D3D12SDKPath`) gets that folder's `D3D12Core.dll` loaded when `d3d12.dll` loads, as Windows does. D3DMetal's `d3d12.dll` leaves it out, and GTA V Enhanced then stops with `ERR_GFX_D3D_NOD3D12`. | Apple, not yet |
| **0017** Direct3D 12 queue stubs | D3DMetal's command queue methods are native macOS code that `VirtualQuery` reports as free memory. Rockstar's Social Club overlay refuses to hook `ExecuteCommandLists` and `Signal` there ("Failed to hook DirectX12 DLL"), its interface never starts, and GTA V Enhanced waits on "Initializing" for ever. Before the overlay's renderer loads, those two table entries are pointed at stubs in Windows memory that jump to the native methods. | Apple, not yet |
| **0020** Per-game graphics | `PORT_METALFX_FILE` names a file of Steam install folders, one to a line. A program under `steamapps/common/<folder>` starts with `D3DM_ENABLE_METALFX=1`: D3DMetal shows it an NVIDIA GPU with DLSS and runs DLSS on MetalFX. `PORT_GPU` names the card to show it, the one closest to this Mac's GPU, because games pick their automatic settings by looking the card up and D3DMetal's own answer is an NVIDIA card with an AMD number. Read as each program starts, so Port can change the list without restarting Steam. `PORT_D3DMETAL4` and `PORT_D3DMETAL4_FILE` do the same for a second, newer D3DMetal in `Engine/d3dmetal-4`: listed games load it, everything else passes over it. Port lists the games that have been tried with it (`Game.usesMetalFX`), and their pages carry a MetalFX badge. | — |
| **0022** A current graphics driver version | D3DMetal's NvAPI always answers driver 560.88 or 561.09, from 2024, and Wine's device entry said 35.0.10.1000, which reads as NVIDIA driver 10.00, and its DXGI adapter answers `CheckInterfaceSupport` with -1. Deadlock warns that the driver is out of date. All three now say 999.99, as DXMT does; 616.41, which D3DMetal 4.0 beta 3 answers, was already too old for the game. | Apple, not yet |
| **0023** Direct3D 9 answers for modern games | Source 2 games draw with Direct3D 11 but ask Direct3D 9 at startup which driver there is. Wine takes an NVIDIA card it doesn't know for a GeForce 6 and says 307.83, from 2012 (this, not 0022's answers, is the one behind Deadlock's driver warning). | Wine, not yet |
| **0032** Pictures the size of the window on Retina | On a Retina screen a game that asked for a picture "the size of the window" drew into one a quarter of the size and only its top left corner showed. The graphics layer asks the view for its frame from its own thread and takes the answer as pixels, where it is in points. Off the main thread the view now answers in pixels. | Wine, not yet |
| **0005** Motion blur | Optional motion blur, drawn into each frame just before it is shown. `PORT_MOTION_BLUR=<ms>` turns it on and `PORT_MOTION_BLUR_MODE` picks `blend` (mix each frame with the ones before it) or `flow` (estimate how the picture moved and smear along it). `PORT_MOTION_BLUR_FILE` names a file saying the same (`off`, `blend 32`, `flow 16`) that the engine rereads twice a second, which is how Port's Motion blur setting changes it while a game runs. | — |
| **0038** Frame event | For every frame, CrossOver's code told the window's thread that a frame was coming: an event made, a lock taken, a thread woken. All that thread does with it is show the game's view if another was showing, which after the first frame is nothing. It is now sent while the view is hidden, and once a second besides. | CodeWeavers, not yet |
| **0039** Raw mouse, paced | A fast mouse reports up to a thousand times a second, and every report sent on woke the game's window thread. Movement is now added up and sent at most every 4 ms; none is lost. Wine has since taken mouse input out of this queue altogether, which needs more of Wine than 11.0 has. | – |
| **0040** Clear cursor | Wine's merge request 11880: the cursor is hidden by showing a clear one, because hiding it outright makes macOS hold a game to the display's refresh rate while the mouse moves. Port adds two things: the clear image has real pixels, and the game's cursor, the clear one or one it drew itself, is set again after movement, clicks and scrolls, which AppKit and Port's raw mouse otherwise undo. | Wine has it as !11880 |
| **0041** Competitive mode | Port's setting: the game's layer keeps two drawables, not three, and the raw mouse cannot be turned off. Also: whether to send the frame event (0038) is looked into ten times a second, not every frame. | – |
| **0042** Game resolution | Port's setting: a game is given a share of the display's pixels (half to all), and each frame is stretched over the same screen. The display is never switched to another size. Everything that turned Mac points into Windows pixels by doubling multiplies by one factor instead, across and down separately. A game's own menu lists the smaller shares and the usual sizes that fit the display and are about its shape; picking one changes the share for every program of the session at once, and the game stays in its full-screen space. A size of another shape than the screen isn't offered yet. | – |

## Sound

| Patch | What it does, and why | Report to |
|---|---|---|
| **0003** Microphone permission never hangs | Asking macOS for the microphone no longer waits forever; the loader declares microphone use. Without this a game hangs the first time it opens the mic. | Wine, not yet |
| **0016** Microphone never blocks | Opening a microphone asks macOS's audio service a question it does not answer while a permission prompt is unanswered or the screen is locked, and the program that asked hangs with it: Steam stalled while starting. The driver now asks on a separate thread, waits three seconds at most, and otherwise gives the program a microphone that records silence. A capture stream macOS never feeds also delivers silence instead of nothing. | Wine, not yet |
| **0019** Sound follows the output, without crackle | Sound crackled in Deadlock. A program that queues one 10 ms period at a time had less waiting than the 512 frames macOS took at once, and came up short about 17 times a second. The driver now keeps one more period in hand that the program is not told about, and has macOS take half a period at a time. `steam.log` says `port audio: ran dry` when playback still runs out. Sound played to the default device also follows the Mac when another output is picked; before, it stayed on the old one. | Wine, not yet |
| **0036** Microphone timeout race | A fault in 0016. When macOS answered at the very moment the three seconds ran out, the waiting program freed its note of the request while the asking thread was still about to use it, and the game could crash. The thread now finishes with the note before the lock is let go, and the waiter takes the lock before freeing it. | — |

## Mouse and keyboard

| Patch | What it does, and why | Report to |
|---|---|---|
| **0025** Raw mouse | Wine passes on the Mac cursor's movement: scaled by the tracking speed, doubled on a Retina screen, and about 120 updates a second however fast the mouse reports. While a game has the mouse to itself (cursor hidden and confined), movement now comes from the Game Controller framework: every report, in the mouse's own counts. Clicks and scrolling then carry no position, which would turn the view. A pointing device that doesn't report that way falls back to the cursor. `PORT_RAW_MOUSE=0` turns it off; `port mouse:` lines in the log count both. | Wine, not yet |
| **0015** Default keyboard layout | A program can activate the layout handle `GetKeyboardLayout` gave it. Windows' default handle has the language in both halves (`0x04090409`); the Mac driver listed the same layout as `0x00000409` and refused the first, and GTA V Enhanced retried that forever on its loading screen. | Wine, not yet |
| **0021** Command-Q closes the game | Wine quits a program only on Option-Command-Q, by ending it on the spot, and passes plain Command-Q to the program as a key press. Command-Q now asks the window to close, as Alt-F4 does, so a game can save; one whose window is still up five seconds later is ended. Option-Command-Q still ends it at once. | Wine, not yet |
| **0031** Games say when they are quitting | When a game is asked to quit (0021), the engine posts the notification `PortGameQuitting` with its process number, so Port can show that the game is quitting from that moment instead of when it is finally gone. | — |

## Windows and the Dock

| Patch | What it does, and why | Report to |
|---|---|---|
| **0008** Dock name from the program | Tells the Dock what to call a program that isn't an app, with the call browsers use for their helper processes. It does nothing on a macOS that lacks the call. 0018 builds on it. | — |
| **0018** One named, Mac-shaped Dock icon | Steam is one Dock icon called Steam, and a game is one called by its name, in the shape of a Mac icon. The Dock labels a program that is not an app with the name of the file it runs from, which was the loader, `wine`. Steam's helper (which owns Steam's windows) and anything under `steamapps/common/<Game>/` now run from a hard link to the loader named `Steam` or `<Game>`, kept in `port-dock-names` in the user's cache folder; the firewall may ask about each of those once. `PORT_NAMED_LOADER_LINKS=1` names every program this way. `steam.exe` shows its windows without a Dock icon, so Steam is not there twice. The helper is in the Dock only while Steam has a window on screen or minimized, so a Steam that Port runs in the background to start a game has no icon at all; macOS will not unhide an app that is out of the Dock for another app, so Port posts the distributed notification `PortShowSteam` and the helper unhides itself. The program's Windows icon is cut to a rounded square; one that is not a full square (Steam's is a disc) is set on a plate in its own colours. | — |
| **0027** Dock icon follows the icon style | The plate behind an icon that is not a full square was white whatever the icon style in System Settings > Appearance. macOS redraws the icons of apps to match that setting, but shows the picture a running program hands the Dock as it is. The plate is now dark for dark icons, and the whole icon is grey for clear and tinted ones. Read when the program starts. | — |
| **0009** Rounded corners for frameless windows | A Windows program that draws its own frame (Steam, most launchers) gets a borderless Mac window with square corners. They are rounded the way macOS rounds its own windows. Left alone: windows with a Mac title bar, full-screen and screen-sized windows, shaped or see-through ones, and small ones such as menus and tooltips. | — |
| **0028** Shadows for frameless windows | The rounded corners of 0009 came with a shadow for every frameless window. A window now keeps track of whether Windows asked for a shadow, apart from the one rounding adds, so the two no longer get mixed up when the window changes. | — |

## Full screen

| Patch | What it does, and why | Report to |
|---|---|---|
| **0029** Full-screen spaces for games | A game that fills the screen gets a full-screen space of its own, like a Mac app: swipe away from it, open Mission Control, come back. Wine instead puts a screen-sized window above everything else. The patch follows the game in and out of the space, including a game that shrinks its window on the way in and a person who takes it out by hand. `PORT_FULLSCREEN_SPACE` turns it on. | — |
| **0030** Games below the notch | With `PORT_FULLSCREEN_SPACE=2` a game stays below the notch, and the screen it is shown starts where the notch ends (1512 x 950 on a 1512 x 982 display), so nothing is drawn behind it and the mouse lines up. The 16:10 size macOS offers there is accepted as full screen too. | — |
| **0033** The display keeps its size in a space | In a full-screen space a game is offered the display's own size and nothing else. Switching the Mac's real display mode takes the whole display away from macOS, which a space can't live with: the game froze in a corner with a tiny cursor, and Command-Q no longer reached it. | — |
| **0034** A full-screen window fits its display | A window as big as its screen and without a title bar, but a menu bar's height too low, counts as full screen. macOS kept it under the menu bar while it still had a title bar, and the game then went full screen without moving it. This showed on displays without a notch. | — |

## Under the hood

| Patch | What it does, and why | Report to |
|---|---|---|
| **0004** msync leaks | Two leaks of wait-list entries in the sync layer, and the warning that printed on every wait once its pool ran out. Since 26.6 a thread that leaves a wait early is counted off its objects once; it was counted off twice, so a signal could find no waiter and wake nobody. | CodeWeavers, not yet |
| **0037** Yield and sleep | `Sleep(0)` and `SwitchToThread()` used `sched_yield()`, which on a Mac also lowers the thread's priority for a while, and every timed sleep yielded first. Both are now as Wine 11.23 has them: `swtch()` to yield, `nanosleep` to sleep. Copied from Wine, so there is nothing to report. | – |
| **0026** Port's own names | CrossOver's Wine calls the Windows user "crossover" and its loader `com.codeweavers.CrossOver.wineloader`. They are now "port" and `sh.cmf.port.engine`, so Port doesn't pass for CrossOver. Port renames the user's folder in an existing cellar (`Cellar.adoptUserName`) and copies the finished Metal shaders, which macOS keeps by that identifier. `CryptUnprotectData` uses the user name in its key, so it tries the old one when the new one doesn't fit; logins saved before still open. | — |

## MoltenVK

One patch, in [`engine/patches-moltenvk`](../engine/patches-moltenvk), made for Red Dead Redemption 2. Report to: MoltenVK, not yet.

- Only a linear image keeps its content in mapped memory. For any other image, copying that memory over the texture
  damaged what the game had uploaded; it is now left alone.
- Metal refuses a pipeline that blends with the second colour of a fragment shader that writes none. Vulkan allows
  it. The pipeline is tried again reading that colour as zero.
- Metal has no cull distance, and the shader converter wrote to an output it never declared, so the shader didn't
  compile. Those writes are dropped; the geometry they would have culled is drawn instead.

## Settings, not patches

Three registry settings are applied when the cellar is created (`WindowsSettings.applySteamDefaults`): Windows tray
icons hidden, Steam's GPU web views off, and D3DMetal's stand-in GPU driver DLLs kept away from Steam's helper.
