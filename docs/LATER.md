# Later

Bigger jobs that are decided on but not started. Each one gets its own round of work and testing, after the
release that is under way. Written 2026-12-17.

## 1. Scaling: lower resolutions in full screen

**What you'd get:** pick a lower resolution in a game's settings while it has a full-screen space of its own, and
the picture is stretched to fill the screen. More fps on demanding games.

**Today:** in a full-screen space a game is offered the display's own size and nothing else (patch 0033). That was
done because the stock behaviour switches the Mac's real display mode, which froze Aimlabs, shrank the cursor and
killed ⌘Q.

**The plan:** never switch the real display. Make the resolution change pretend: the game is told it got the size
it asked for, and Iridium stretches the picture. That means turning the engine's fixed "one game pixel is one Mac
pixel" rule (the Retina factor of 2 in `macdrv_cocoa.h`, `cocoa_app.m`, `cocoa_window.m`, `cocoa_cursorclipping.m`,
`display.c`, `gdi.c`, `surface.c`) into a factor that can change, probably one each for width and height.

**Why it is risky:**
- It touches the window code, the mouse position, the raw mouse, the cursor size and what the game is told about
  the display, all at once.
- Mistakes show up as aim that is slightly off, not as crashes.
- Steam and the game are separate programs on one screen and both must learn the new factor at the same moment.
- Stretching in the wrong place costs fps or sharpness.

**How to build it safely:** behind a switch, with today's behaviour as the default. Test in Deadlock (mouse feel,
fps) and Aimlabs (the resolution change that used to freeze) before turning it on.

**Size:** about a day, plus testing.

## 2. Sign-in pages inside games (shared pictures between programs)

**What you'd get:** games with a browser built into them can show their pages. Aimlabs' "Log in to play missions"
is the known one: its sign-in loads forever.

**The cause, measured:** the game's browser runs as a helper program. The game makes a picture both programs can
share and the helper draws the page into it. D3DMetal doesn't share pictures between programs at all:
`IDXGIResource::GetSharedHandle`, `ID3D11Device::OpenSharedResource` and `OpenSharedResource1` all answer
"Unsupported API" (`E_NOTIMPL`, 80004001). Aimlabs' `Player.log` and the helper's `log-chromium.txt` show the same
two failures. It is broken on Linux under Proton too, with no known workaround.

**The plan:** a stand-in inside Iridium, for any game, not a special case for Aimlabs:
1. A game asks to share a picture: hand back a ticket of our own in place of the failure.
2. The helper opens the ticket: give it an ordinary picture of its own.
3. Each time the helper has drawn, copy the pixels to the game's picture through shared memory.

Both things this needs work on D3DMetal today: filling a picture from memory, and reading one back (11 ms for
256 x 256 in the first test, so fine for a sign-in page and too slow for video).

**Why it is risky:**
- It sits between every game and the graphics layer. It must act only on pictures a game marks as shared, and
  every game we care about needs an fps check afterwards.
- How to load it beside Apple's files isn't settled (D3DMetal's own `d3d11.dll` and `dxgi.dll` replace Wine's).
- Sharing is the first thing that fails. There may be more behind it.

**Size:** a few days. The largest thing attempted in the engine so far.

**The test program:** a small Windows program that asks for each kind of shared picture and prints what comes back.
It was written in a temporary folder and should be written again under `engine/` when this starts.

## Smaller things waiting
- Picking which cloud save to keep inside Port. Steam answers it with an internal call
  (`SteamClient.Cloud.ResolveAppSyncConflict`) reachable only through its debugging port, which is fragile. One
  lead not tried: `cloud_force_conflict`, which may make a conflict on purpose for testing.
- The Steam helper that keeps running after Steam quits when its window draws with the graphics card. Port ends
  it after ten seconds; the cause isn't known.
- Aimlabs hangs when it quits.
- Classic: going from true full screen to a window is buggy.
- Mouse stutter while Deadlock loads.
