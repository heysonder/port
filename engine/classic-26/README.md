# Classic

The window code of Port 1.1 (engine 26.3.0-2), with one bug taken out of it: `winemac.so` is what `engine/patches-26`
0001 to 0027 and 0032 build. 0032 is the fix for a game's picture showing only its top left quarter in Window mode
on a Retina screen; without it the file is 1.1's, byte for byte apart from the build's own id. The two `winemac.drv`
are as published.

With Settings > Games > Full screen set to Classic, Port puts this folder first where Wine looks for its parts, so
games and Steam are drawn by these files and the newer window code is never loaded. `scripts/stage-engine.sh` copies
the folder into the engine and checks that the files are still these:

    1ef23464f38f945691a07d4b47bafe37495a1542  x86_64-unix/winemac.so
    068729c0b5ac7fb843d9f150bcec197c048055a1  x86_64-windows/winemac.drv
    22a5e53b55bbb69995f1badf7ff8e01d987c127c  i386-windows/winemac.drv
