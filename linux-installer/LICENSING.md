# Licensing

This is a plain-language summary, not legal advice.

## What's in this folder, and under which license

| Part | License | Why |
| --- | --- | --- |
| `patches/*.patch` (the winex11 change) | **LGPL-2.1-or-later** | It modifies Wine's `dlls/winex11.drv`, which is LGPL-2.1-or-later. A modified version of an LGPL library is under the same license. |
| Any `winex11.so` built from the patch, including a prebuilt one | **LGPL-2.1-or-later** | It's a compiled, modified Wine library. |
| `install.sh`, `lib/*.sh`, launcher template, docs | **LGPL-2.1-or-later** (author's choice, see below) | Keeps the whole folder under one license, matching Wine. |
| Wine source | LGPL-2.1-or-later, © the Wine project authors | Not included. Fetched at build time from ValveSoftware/wine. |
| Proton | Valve's Proton license (BSD-3-Clause for Proton's own files; each bundled component has its own) | Not included or redistributed. The installer copies the Proton already on your machine into another local folder, which is not distribution. |
| Steam Runtime SDK container image | Valve's terms | Used only as a build environment. Not included. |
| RuneLite, RuneMod, the OSRS client | Their own licenses and terms | Not included, not modified. Installed with their official installers. |

The full LGPL 2.1 text is in [`LICENSES/LGPL-2.1.txt`](LICENSES/LGPL-2.1.txt) (copied from Wine's own `COPYING.LIB`).
The "or later" option lets anyone also use LGPL 3, as Wine does.

**Script license choice:** LGPL-2.1-or-later for the scripts is a default, picked so the
folder has one license. Shell scripts that only *call* the build are not a derivative of Wine, so
MIT or another license would also be fine. If you change it, add that license's text to `LICENSES/`
and update the table above. Each script should start with a header like:

```bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 <author>
```

## What the patch file must carry

LGPL 2.1 section 2(a) asks that modified files carry prominent notices that they were changed,
and the date. Put this header at the top of the patch (above the first `diff --git` line, where
`git apply` and `patch` ignore it):

```
RuneMod on Linux: onscreen cross-process child window for winex11.
SPDX-License-Identifier: LGPL-2.1-or-later
Modifies Wine (ValveSoftware/wine 4c5e47d, the wine submodule of Proton
experimental-11.0-20261123b): dlls/winex11.drv/bitblt.c, init.c, window.c, x11drv.h.
Changed 2026-11-29/30 by <author>.
Active only when WINE_X11_ONSCREEN_CHILD=1 is set.
```

Keep the existing Wine copyright headers in the patched files untouched (the patch doesn't remove
them; it shouldn't in future versions either).

## If you only publish the repository (the default plan)

Publishing the patch, the build script and the installer is the simple case. You're distributing
LGPL source, so:

- Keep the patch under LGPL-2.1-or-later with the header above.
- Include `LICENSES/LGPL-2.1.txt`.
- Record the exact upstream it applies to: ValveSoftware/wine commit `4c5e47d` (from Proton tag
  `experimental-11.0-20261123b`) in `patches/manifest.json` and in this file.

Users build `winex11.so` themselves on their own machine. Nothing binary is distributed.

## If you distribute a prebuilt winex11.so

Then you're distributing an LGPL binary, and you must make the complete corresponding source
available. Do all of these:

1. **Ship the source next to the binary**, not just a link to someone else's repository. The
   simplest compliant option (LGPL 2.1 section 4) is to offer the source from the same place as
   the binary: in the same release, attach a tarball of ValveSoftware/wine at the exact commit with
   the patch already applied (or the pristine tarball plus the patch), plus the build script and
   the container image tag used.
2. **Ship `manifest.json`** with the Proton version, Wine commit, container image tag and sha256 of
   the `.so`, so anyone can reproduce it.
3. **Include the LGPL text** and a short notice next to the binary, for example:
   > `winex11.so` is a modified build of Wine's X11 driver, licensed under the GNU LGPL 2.1 or later.
   > Source: `wine-4c5e47d-runemod.tar.xz` in this release. Build: `lib/build-winex11.sh`.
4. If you ever stop hosting the source in the same place, LGPL 2.1 section 6(c) lets you instead
   include a **written offer, valid for at least three years**, to supply the source for no more
   than the cost of distribution. Hosting the tarball alongside is easier.

LGPL also requires that users can replace the library with their own modified version. That's
already true here: it's a standalone `.so` file in a Proton copy, and the build script lets anyone
rebuild it.

## Upstream references

- Wine: https://gitlab.winehq.org/wine/wine (license: `COPYING.LIB`, `LICENSE`)
- Valve's Wine fork used by Proton: https://github.com/ValveSoftware/wine
- Proton: https://github.com/ValveSoftware/Proton (license: `LICENSE`)
