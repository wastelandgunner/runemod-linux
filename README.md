# RuneMod on Linux

Run [RuneMod](https://runemod.net) (RuneLite + an Unreal Engine renderer) on Linux through Proton,
without the renderer flickering.

The fix is a small, opt-in patch to Wine's X11 driver (`winex11.so`). With
`WINE_X11_ONSCREEN_CHILD=1`, RuneMod's cross-process renderer window becomes a real X child
window of RuneLite's frame, clipped the way Windows clips it, instead of being blitted offscreen.
Your original Proton is never modified; the installer patches a copy.

- **Start here:** [`linux-installer/`](linux-installer/README.md): an interactive installer that
  builds the patched driver in Valve's own Proton SDK container and sets everything up.
- `T5-winex11/`: the development notes, patch history and self-tests (test programs that embed a
  GL window across processes and check for flicker, alignment and clipping).
- `T1-wayland-test.sh`: an earlier experiment with Wine's Wayland driver (not needed).

Tested with Proton Experimental `experimental-11.0-20261123b` on KDE Plasma (Wayland, through
XWayland) with an AMD GPU.

This project never automates, injects input into or modifies RuneLite, RuneMod or the game client.

License: LGPL-2.1-or-later (see [`linux-installer/LICENSING.md`](linux-installer/LICENSING.md)).
