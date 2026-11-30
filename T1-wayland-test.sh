#!/usr/bin/env bash
# T1: test RuneMod under Wine's Wayland driver (winewayland.drv) on KDE Plasma Wayland.
#
# You run this yourself. It never touches the running game: it only flips one
# Wine registry value in the RuneMod prefix, launches RuneLite the same way the
# brief does, and greps the Proton log afterwards.
#
# Copy to: $HOME/RuneMod/T1-wayland-test.sh
# Run with bash (works from fish):  bash T1-wayland-test.sh <command>
#
# Commands, in the order you'd normally use them:
#   check        Show session type, Proton version, whether this Proton ships winewayland, current driver setting
#   enable       Set the prefix's graphics driver to Wayland (HKCU\Software\Wine\Drivers\Graphics=wayland)
#   run          Launch RuneLite/RuneMod under Wayland with PROTON_LOG=1, then summarise the log on exit
#   run-verbose  Same, plus +waylanddrv tracing (big log: keep the run to ~1 minute on the login screen)
#   summary      Re-run the log summary on the newest log
#   stop         Kill everything still running in the prefix (wineserver -k), e.g. after a stalled launch
#   disable      Remove the registry value (back to Proton's default: X11 via XWayland)
#   baseline     Launch under X11 with PROTON_LOG=1, for a like-for-like comparison log
#
# Close RuneLite, RuneMod and anything else in this prefix before enable/disable.

set -euo pipefail

WINEPREFIX="${WINEPREFIX:-$HOME/Games/runemod}"
GAMEID="${GAMEID:-umu-default}"
PROTONPATH="${PROTONPATH:-$HOME/.local/share/Steam/steamapps/common/Proton - Experimental}"
RUNELITE_EXE="$WINEPREFIX/drive_c/users/steamuser/AppData/Local/RuneLite/RuneLite.exe"
OUTDIR="${OUTDIR:-$HOME/RuneMod/logs/T1}"
export WINEPREFIX GAMEID PROTONPATH

die() { echo "ERROR: $*" >&2; exit 1; }

prefix_busy() {
    # Any Wine process whose environment points at this prefix?
    local pid
    for pid in $(pgrep -f 'wineserver|\.exe' 2>/dev/null || true); do
        if tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | grep -qx "WINEPREFIX=$WINEPREFIX"; then
            return 0
        fi
    done
    return 1
}

need_idle() {
    if prefix_busy; then
        die "something is still running in $WINEPREFIX. Close RuneLite/RuneMod and wait ~10 s (wineserver exits on its own), then retry."
    fi
}

cmd_check() {
    echo "== Session"
    echo "XDG_SESSION_TYPE=${XDG_SESSION_TYPE:-unset}  WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-unset}  DISPLAY=${DISPLAY:-unset}"
    [ -n "${WAYLAND_DISPLAY:-}" ] || echo "WARNING: WAYLAND_DISPLAY is not set, the Wayland driver cannot connect."
    echo "== Proton"
    [ -d "$PROTONPATH" ] || die "PROTONPATH not found: $PROTONPATH"
    head -1 "$PROTONPATH/version" 2>/dev/null || true
    if find -L "$PROTONPATH/files" -iname 'winewayland*' 2>/dev/null | grep -q .; then
        echo "winewayland.drv: present"
        find -L "$PROTONPATH/files" -iname 'winewayland*' 2>/dev/null | sed 's/^/  /'
    else
        echo "winewayland.drv: NOT FOUND in this Proton build. Wayland test is impossible with it."
    fi
    if grep -q 'PROTON_ENABLE_WAYLAND' "$PROTONPATH/proton" 2>/dev/null; then
        echo "This Proton's launcher script knows PROTON_ENABLE_WAYLAND."
    else
        echo "This Proton's launcher script ignores PROTON_ENABLE_WAYLAND (expected for Valve Proton). Use 'enable' instead."
    fi
    echo "== Desktop / GPU"
    command -v kwin_wayland >/dev/null && kwin_wayland --version 2>/dev/null || true
    command -v vulkaninfo >/dev/null && vulkaninfo --summary 2>/dev/null | grep -E 'driverInfo|deviceName' | head -2 || echo "(install vulkan-tools for Mesa version)"
    echo "== Prefix driver setting"
    if prefix_busy; then
        echo "(prefix busy, skipping registry query)"
    else
        umu-run reg query 'HKCU\Software\Wine\Drivers' /v Graphics 2>/dev/null | grep -i graphics \
            || echo "Graphics value not set (default order mac,x11,wayland, so X11 is used)"
    fi
}

cmd_enable() {
    need_idle
    umu-run reg add 'HKCU\Software\Wine\Drivers' /v Graphics /t REG_SZ /d wayland /f
    echo "Done. The prefix now uses winewayland.drv. Undo with: bash $0 disable"
}

cmd_stop() {
    "$PROTONPATH/files/bin/wineserver" -k 2>/dev/null || true
    sleep 3
    if prefix_busy; then
        echo "Still running; force-killing processes in this prefix."
        local pid
        for pid in $(pgrep -f 'wineserver|\.exe' 2>/dev/null || true); do
            tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | grep -qx "WINEPREFIX=$WINEPREFIX" && kill -9 "$pid" 2>/dev/null || true
        done
    fi
    prefix_busy && echo "Some processes survived, check with: pgrep -af wine" || echo "Prefix is idle."
}

cmd_disable() {
    need_idle
    umu-run reg delete 'HKCU\Software\Wine\Drivers' /v Graphics /f || true
    echo "Done. The prefix is back on Proton's default (X11 through XWayland)."
}

launch() {
    local label="$1" extra_log="$2"
    [ -f "$RUNELITE_EXE" ] || die "RuneLite.exe not found: $RUNELITE_EXE"
    need_idle
    mkdir -p "$OUTDIR"
    local stamp; stamp="$(date +%Y%m%d-%H%M%S)"
    local logdir="$OUTDIR/$stamp-$label"
    mkdir -p "$logdir"
    echo "Logs: $logdir"
    echo "Launching. Use the client yourself as normal; close it when done and the summary prints."
    (
        export PROTON_LOG="${extra_log:-1}" PROTON_LOG_DIR="$logdir"
        # Plain launch: no gamescope, no virtual desktop.
        umu-run "$RUNELITE_EXE"
    ) > "$logdir/umu-stdout.txt" 2>&1 || true
    # Copy RuneMod's own logs from this run next to the Proton log.
    cp -f "$WINEPREFIX/drive_c/users/steamuser/.runemod/logs/"RM_*_log.txt "$logdir/" 2>/dev/null || true
    summarize "$logdir"
}

summarize() {
    local logdir="${1:-}"
    if [ -z "$logdir" ]; then
        logdir="$(ls -1dt "$OUTDIR"/*/ 2>/dev/null | head -1 || true)"
        [ -n "$logdir" ] || die "no logs in $OUTDIR"
    fi
    local log; log="$(ls -1t "$logdir"/steam-*.log 2>/dev/null | head -1 || true)"
    [ -n "$log" ] || die "no steam-*.log in $logdir (did PROTON_LOG work?)"
    local out="$logdir/summary.txt"
    {
        echo "Log: $log"
        echo "== Which graphics driver loaded (per process)"
        echo "winewayland loads: $(grep -ci 'winewayland' "$log" || true)"
        echo "winex11 loads:     $(grep -ci 'winex11' "$log" || true)"
        grep -iE 'Loaded L".*(winewayland|winex11)' "$log" | head -10 || true
        echo "== Processes that loaded the renderer"
        grep -i 'RuneMod-Win64-Shipping' "$log" | head -3 || true
        echo "== Wayland driver init (verbose runs show wl_display=... when the compositor connection worked)"
        grep -E 'waylanddrv:wayland_process_init|winediag:nodrv|explorer process failed' "$log" | sed -E 's/^[0-9.]+://' | sort | uniq -c | head -10 || true
        echo "== Wayland driver errors"
        grep -iE 'err:waylanddrv|Failed to create (client )?wl_subsurface|Failed to create vulkan wayland surface' "$log" | sort | uniq -c | head -20 || true
        echo "== Vulkan / present warnings"
        grep -iE 'OUT_OF_DATE|SURFACE_LOST|Swapchain size .* does not match|Swapchain window .* is invalid' "$log" | sed -E 's/^[0-9.]+://' | sort | uniq -c | sort -rn | head -10 || true
        echo "== Subsurface attach traces (run-verbose only)"
        echo "client subsurface reconfigures: $(grep -c 'wayland_surface_reconfigure_client' "$log" || true)"
        grep 'wayland_surface_reconfigure_client' "$log" | awk -F: '{print "pid " $2}' | sort | uniq -c | head || true
        echo "== Other process window FIXMEs"
        grep -iE 'other process window|foreign' "$log" | sed -E 's/^[0-9.]+:[0-9a-f]+:[0-9a-f]+://' | sort | uniq -c | sort -rn | head -10 || true
        echo "== Log size"
        du -h "$log" | cut -f1
    } | tee "$out"
    echo "Summary saved: $out"
}

case "${1:-}" in
    check)       cmd_check ;;
    enable)      cmd_enable ;;
    disable)     cmd_disable ;;
    stop)        cmd_stop ;;
    run)         launch wayland "1" ;;
    run-verbose) launch wayland-verbose "+waylanddrv,warn+vulkan,warn+win" ;;
    baseline)    cmd_disable; launch x11 "1" ;;
    summary)     summarize "${2:-}" ;;
    *) sed -n '2,23p' "$0"; exit 1 ;;
esac
