# T5: patched winex11 for RuneMod's cross-process renderer window

## What it changes
Stock Proton renders a Vulkan/GL window whose top-level belongs to another process *offscreen*,
then blits each frame into the foreign top-level's X window. RuneLite's own painting of that
same X window then overwrites the blit, so whichever lands last wins (the flicker).

With `WINE_X11_ONSCREEN_CHILD=1` the patched `winex11.so`:
1. Reparents the renderer's X client window into RuneLite's top-level X window as a real,
   mapped, raised X child at the right position. Vulkan presents straight into it, so there's no blit.
2. Makes RuneLite's own painting use `ClipByChildren` so it can't draw over the renderer. This covers both GDI window-surface
   flushes and v2's offscreen client-surface present blits, which is how Java2D's D3D9 canvas reaches the screen.
   (`WINE_X11_ONSCREEN_CHILD_NOCLIP=1` turns this part off for diagnosis.)
Without the env var the driver behaves the same as stock.

Source: ValveSoftware/wine 4c5e47d (the wine submodule of Proton tag experimental-11.0-20261123b).
Patch: T5-onscreen-child.patch (dlls/winex11.drv/init.c, bitblt.c, x11drv.h). Only x86_64-unix/winex11.so is replaced.
Built in registry.gitlab.steamos.cloud/proton/steamrt4/sdk/x86_64:4.0.20260714.251823-0 (Proton's own build image).
The linked libraries, X extensions and exported symbols match the shipped winex11.so. The only new imports are XRaiseWindow and XMapRaised.

Installed copy: ~/.steam/root/compatibilitytools.d/Proton-Exp-11-OnscreenChild (the original Proton Experimental is untouched)
Remove with: rm -rf ~/.steam/root/compatibilitytools.d/Proton-Exp-11-OnscreenChild

## Self-test (own test windows only, no game)
test/: parent.exe paints a toplevel solid red at 60 Hz. child.exe (a separate process) SetParents a GL window into it
and clears it green. sample.py reads the centre pixel of the *test* window about 900 times over 4 s.
- stock Proton Exp:        red 918 / green 16   (the fight reproduces)
- patched, hack on:        green 935 / red 0
- patched, NOCLIP:         green 634 / red 299 (so the clip part matters when the parent repaints)
- v1 with an in-process GL canvas in the parent (like Java2D D3D9): green 778 / red 155. This is the bug seen in real use.
- v2 with an in-process GL canvas: green 935 / red 0. v2 with a GDI parent: green 934 / red 0.
- The log now prints `HACK: reparenting client window ...` (ERR level), so a normal PROTON_LOG confirms the reparent happened.

## Run
bash $HOME/RuneMod/T5-winex11/T5-launch.sh        # test
bash $HOME/RuneMod/T5-winex11/T5-launch.sh off    # same build, hack off (control)
bash $HOME/RuneMod/T5-winex11/T5-launch.sh noclip # diagnostic

## Rebuild after editing wine/dlls/winex11.drv
cd $HOME/RuneMod/T5-winex11 && podman run --rm -v "$PWD":/work:Z -w /work registry.gitlab.steamos.cloud/proton/steamrt4/sdk/x86_64:4.0.20260714.251823-0 bash /work/build.sh

## v4: clip the renderer like Windows does
RuneMod's renderer HWND is as big as the whole RuneLite frame (2558x1438 in a real log) and is parented to the game
canvas. Windows clips a child HWND to its parent, so the sidebar stays visible there. v4 applies the HWND's Win32
visible region (SYSRGN, honouring the window's clip styles) to the X child as an XShape bounding region.
Self-test `side` mode: the renderer is parented to a 250 px canvas but sized 400x300. Canvas samples are green 906/906,
and sidebar samples always show the parent's own paint. v3 showed green in the sidebar (908/908).
