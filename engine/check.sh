#!/bin/zsh
# Looks for newer versions of what Port's engine is made from. Changes nothing.
#   engine/check.sh                 what Port uses beside the newest there is
#   engine/check.sh --try 26.4.0    also downloads that CrossOver source and says which of Port's patches still fit it
set -uo pipefail
cd "$(dirname "$0")"; WORK=$PWD/work
page() { curl -sfL --max-time 30 "$1" || true; }
newest() { sort -uV | tail -1; }
release() { page "https://api.github.com/repos/$1/releases?per_page=30" | /usr/bin/python3 -I -c 'import json,sys
try: print("\n".join(r["tag_name"] for r in json.load(sys.stdin) if not r["prerelease"]))
except Exception: pass' | grep -E "$2" | sed -E "$3" | newest; }
row() { local state="up to date"; [[ -z $3 ]] && state="couldn't check"; [[ -n $3 && $2 != $3 && $(print -l $2 $3 | newest) == $3 ]] && state="NEWER"; printf '%-34s %-10s %-10s %s\n' "$1" "$2" "${3:--}" "$state"; }

used=$(grep -oE 'crossover-sources-[0-9.]+[0-9]' build.sh | head -1 | grep -oE '[0-9.]+$')
gptk=$(grep -oE 'Game-Porting-Toolkit-[0-9.-]+[0-9]' build.sh | head -1 | grep -oE '[0-9][0-9.-]*$')
printf '%-34s %-10s %s\n' "" "Port has" "Newest"
row "Wine, from CrossOver's source" "$used" "$(page https://www.codeweavers.com/crossover/changelog | sed 's/<[^>]*>/ /g' | tr -s '[:space:]' ' ' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+ CrossOver' | grep -oE '^[0-9.]+' | newest)"
row "D3DMetal, from Apple's toolkit" "$gptk" "$(release Gcenx/game-porting-toolkit '^Game-Porting-Toolkit-[0-9]' 's/^Game-Porting-Toolkit-//')"
row "MoltenVK" "1.4.1" "$(release KhronosGroup/MoltenVK '^v[0-9.]+$' 's/^v//')"
echo; echo "Wine itself, which CodeWeavers follows: $(page https://dl.winehq.org/wine/source/ | grep -oE '"[0-9]+\.0/"' | tr -d '"/' | newest)"

if [[ ${1:-} == --try && -n ${2:-} ]]; then
  tar="$WORK/downloads/crossover-sources-$2.tar.gz"; tree="$WORK/try-$2"; mkdir -p "$WORK/downloads"
  [[ -f $tar ]] || curl -fL --retry 3 -o "$tar" "https://media.codeweavers.com/pub/crossover/source/crossover-sources-$2.tar.gz" || exit 1
  rm -rf "$tree"; mkdir -p "$tree"; tar -xzf "$tar" -C "$tree" sources/wine || exit 1
  echo; echo "Port's patches on CrossOver $2:"; bad=0
  for p in patches-26/*.patch; do
    if patch -d "$tree/sources/wine" -p1 --dry-run --force --quiet < "$p" >/dev/null 2>&1; then patch -d "$tree/sources/wine" -p1 --force --quiet < "$p" >/dev/null; else echo "   needs work: ${p:t}"; bad=$((bad+1)); fi
  done
  rm -rf "$tree"; (( bad )) && echo "$bad to redo before building." || echo "   all of them fit."
fi
