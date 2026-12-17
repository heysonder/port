# Classic

The window code of Port 1.1 (engine 26.3.0-2), file for file as it was published. It is what `engine/patches`
0001 to 0027 build.

With Settings > Games > Full screen set to Classic, Port puts this folder first where Wine looks for its parts, so
games and Steam are drawn by these files and the newer window code is never loaded. `scripts/stage-engine.sh` copies
the folder into the engine and checks that the files are still these:

    05ba0936c69a8b84460c83f24278df5aa5089861  x86_64-unix/winemac.so
    068729c0b5ac7fb843d9f150bcec197c048055a1  x86_64-windows/winemac.drv
    22a5e53b55bbb69995f1badf7ff8e01d987c127c  i386-windows/winemac.drv
