#!/bin/bash
# Usage: run-test.sh stock|patched|patched-noclip   (test windows only, no game involved)
cd "$(dirname "$0")"
export WINEPREFIX="$PWD/prefix" GAMEID=umu-default PROTON_LOG=1 PROTON_LOG_DIR="$PWD/logs-$1${2:+-$2}"
mkdir -p "$PROTON_LOG_DIR"
case "$1" in
  stock)   export PROTONPATH="$HOME/.local/share/Steam/steamapps/common/Proton - Experimental" ;;
  patched) export PROTONPATH="$HOME/.steam/root/compatibilitytools.d/Proton-Exp-11-OnscreenChild" WINE_X11_ONSCREEN_CHILD=1 ;;
  patched-noclip) export PROTONPATH="$HOME/.steam/root/compatibilitytools.d/Proton-Exp-11-OnscreenChild" WINE_X11_ONSCREEN_CHILD=1 WINE_X11_ONSCREEN_CHILD_NOCLIP=1 ;;
esac
umu-run "$PWD/parent.exe" 14 ${2:-} > "$PROTON_LOG_DIR/stdout.txt" 2>&1 &
python3 ${SAMPLER:-sample.py} 6
wait
grep -h "child frames\|parent hwnd" "$PROTON_LOG_DIR/stdout.txt"
grep -h "HACK: \(WINE_X11\|reparent\|foreign child\)" "$PROTON_LOG_DIR"/steam-*.log 2>/dev/null | sed 's/^.*HACK/HACK/' | sort | uniq -c
