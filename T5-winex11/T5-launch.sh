#!/usr/bin/env bash
# T5: launch RuneLite/RuneMod with the patched winex11 (onscreen cross-process child window).
# You run this yourself. It only sets env vars and calls umu-run, like the normal launch.
#
#   bash T5-launch.sh            patched driver, onscreen child ON (the test)
#   bash T5-launch.sh noclip     same, but parent painting is NOT clipped by the child (diagnostic)
#   bash T5-launch.sh off        patched build with the hack OFF (should behave exactly like stock)
#   bash T5-launch.sh nod3d      hack ON + Java2D D3D pipeline off (standard JVM flag, A/B test only)
#
# Logs go to $HOME/RuneMod/logs/T5/<timestamp>-<mode>/
set -euo pipefail
MODE="${1:-on}"
WINEPREFIX="${WINEPREFIX:-$HOME/Games/runemod}"
# a literal "~" (e.g. from a quoted fish set -x) is not expanded by Wine/umu, so expand it here
case "$WINEPREFIX" in "~"/*) WINEPREFIX="$HOME/${WINEPREFIX#\~/}" ;; esac
export WINEPREFIX
export GAMEID="${GAMEID:-umu-default}"
export PROTONPATH="$HOME/.steam/root/compatibilitytools.d/Proton-Exp-11-OnscreenChild"
RUNELITE_EXE="$WINEPREFIX/drive_c/users/steamuser/AppData/Local/RuneLite/RuneLite.exe"
[ -d "$PROTONPATH" ] || { echo "patched Proton not found: $PROTONPATH"; exit 1; }
[ -f "$RUNELITE_EXE" ] || { echo "RuneLite.exe not found: $RUNELITE_EXE"; exit 1; }
case "$MODE" in
  on)     export WINE_X11_ONSCREEN_CHILD=1 ;;
  noclip) export WINE_X11_ONSCREEN_CHILD=1 WINE_X11_ONSCREEN_CHILD_NOCLIP=1 ;;
  off)    unset WINE_X11_ONSCREEN_CHILD ;;
  nod3d)  export WINE_X11_ONSCREEN_CHILD=1 JAVA_TOOL_OPTIONS="-Dsun.java2d.d3d=false" ;;
  *) sed -n 2,10p "$0"; exit 1 ;;
esac
LOGDIR="$HOME/RuneMod/logs/T5/$(date +%Y%m%d-%H%M%S)-$MODE"
mkdir -p "$LOGDIR"
export PROTON_LOG=1 PROTON_LOG_DIR="$LOGDIR"
# Uncomment for geometry/reparent tracing (bigger log):
# export WINEDEBUG="+x11drv,warn+vulkan"
echo "Mode: $MODE   Logs: $LOGDIR"
umu-run "$RUNELITE_EXE" > "$LOGDIR/umu-stdout.txt" 2>&1 || true
cp -f "$WINEPREFIX/drive_c/users/steamuser/.runemod/logs/"RM_*_log.txt "$LOGDIR/" 2>/dev/null || true
LOG="$(ls -1t "$LOGDIR"/steam-*.log 2>/dev/null | head -1 || true)"
if [ -n "$LOG" ]; then
  echo "== hack active:      $(grep -c 'WINE_X11_ONSCREEN_CHILD enabled' "$LOG" || true) process(es)"
  echo "== reparent events:  $(grep -c 'reparenting client window' "$LOG" || true)"
  echo "== renderer placement:"; grep -h 'HACK: foreign child.*->' "$LOG" | sed 's/^.*HACK: //' | tail -3 || true
  echo "== renderer clipping:";  grep -hE 'HACK: foreign child .*(clipped|unclipped)' "$LOG" | sed 's/^.*HACK: //' | tail -3 || true
  echo "== X errors / crashes:"; grep -iE 'X protocol error|BadWindow|BadMatch|page fault|Unhandled exception' "$LOG" | head -10 || true
  echo "== Vulkan present warnings:"; grep -iE 'OUT_OF_DATE|SURFACE_LOST|suboptimal' "$LOG" | sed -E 's/^[0-9.]+://' | sort | uniq -c | sort -rn | head -5 || true
fi
