N=${${0:A:h}:h}/work/native
export WINEPREFIX=${WINEPREFIX:-$N/prefix} DYLD_FALLBACK_LIBRARY_PATH=/opt/homebrew/lib WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-winemenubuilder.exe=d;mscoree,mshtml=}" WINEDEBUG=${WINEDEBUG:--all}
nat() { local s=$1; shift; "$N/dist/bin/wine" "$@" > /private/tmp/claude-501/s/455021890143/scratchpad/nat.out 2>&1 & local w=$!; for i in {1..$s}; do kill -0 $w 2>/dev/null || break; sleep 1; done; kill -0 $w 2>/dev/null && { echo "(timed out)"; kill -9 $w; }; grep -avE '^\s*$' /private/tmp/claude-501/s/455021890143/scratchpad/nat.out | head -${SHOWN:-25} | cut -c1-260; }
