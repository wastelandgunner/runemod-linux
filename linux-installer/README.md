# RuneMod on Linux (Proton) installer

This folder sets up [RuneMod](https://runemod.net) on Linux under Valve's Proton, and fixes the
renderer flicker that makes it unusable there out of the box.

It does three things:

1. Creates a Wine/Proton prefix and runs the **official** RuneLite for Windows installer in it.
   You then install RuneMod the normal way, with its own installer.
2. Builds a patched copy of one Wine library (`winex11.so`) for **your** Proton version and puts
   it in a *separate copy* of Proton. Your original Proton is never modified.
3. Writes a launcher script, a menu entry and (optionally) a Desktop shortcut that start RuneLite with that Proton copy.

> **What is patched, and what is not.** Only Wine's X11 display driver is changed. RuneLite,
> RuneMod, the game client, its files and its network traffic are not touched. The installer
> never starts, controls or reads the game. See [FAQ: ban risk](#is-this-a-ban-risk).

---

## Why this is needed

RuneMod is a RuneLite client plus a separate Unreal Engine renderer process. The renderer's
window is docked inside RuneLite's window with `SetParent`. On Windows, the desktop compositor
always shows that docked window on top.

Stock Wine/Proton can't do that for a window owned by *another process*. It renders the renderer
offscreen and copies each frame into RuneLite's window, and RuneLite's own repaints of that same
window overwrite it. Whichever lands last wins, so the picture flickers constantly (worst on the
animated login screen). A Wine virtual desktop, gamescope, or Java2D flags do not help, because the
conflict happens inside Wine.

The patch, active only when `WINE_X11_ONSCREEN_CHILD=1` is set:

- Puts the renderer's X window inside RuneLite's X window as a real, mapped child window at the
  correct position, so Vulkan presents straight to the screen with no copy.
- Clips RuneLite's own painting around that child so it can't draw over it.
- Places the child at RuneLite's real client-area offset. The RuneLite process's Wine driver
  publishes that offset as an X window property, so the renderer lines up exactly and mouse
  hover hits the right thing.
- Clips the child to the renderer window's Win32 visible region with an XShape bounding shape,
  the way Windows clips a child window to its parent. RuneMod's renderer window is as big as the
  whole RuneLite frame, so without this it would cover the RuneLite sidebar and panels.

Without that environment variable, the patched driver behaves exactly like stock Proton.

---

## Requirements

| Need | Notes |
| --- | --- |
| Linux, x86_64, an **X11 or XWayland** session | Tested on CachyOS + KDE Plasma (Wayland, via XWayland). Wine's native Wayland driver is not used. |
| Steam with **Proton Experimental** installed | In Steam: Library, search "Proton Experimental", Install. Other Valve Proton builds may work. **Proton-GE and proton-cachyos do not work** (see Troubleshooting). |
| [`umu-launcher`](https://github.com/Open-Wine-Components/umu-launcher) (`umu-run`) | Runs Windows programs with Proton outside Steam. Most distros package it (`umu-launcher`). |
| `podman` **or** `docker` | Used only to build `winex11.so` inside Valve's own Steam Runtime SDK image, so the result matches your Proton. About 2 GB of download the first time. |
| `git`, `curl`, `sha256sum`, `tar` | Standard tools. |
| A Vulkan-capable GPU and driver | RuneMod's renderer is UE5 on DX12 through VKD3D-Proton. Tested on AMD RADV. |
| A RuneMod beta key | From RuneMod. The installer doesn't handle it; RuneMod asks for it on first launch. |
| Disk | About 6 GB: Proton copy ~1 GB, RuneMod's renderer and cache ~5 GB (RuneMod checks for 5 GB free on `C:\`, which is your prefix). |

The installer checks for all of these and tells you what's missing before it changes anything.

---

## Quick start

```bash
cd linux-installer
./install.sh             # interactive, asks before each step
```

Other modes:

```bash
./install.sh --dry-run   # show every folder and action it would use, change nothing
./install.sh --yes       # accept every default without asking
./install.sh --uninstall # remove what the installer created (asks first)
```

When it finishes:

1. The RuneLite Windows installer window opens. Click through it with the defaults.
2. Download the RuneMod installer (`RuneMod Setup.exe`) from the RuneMod site. The installer asks
   for its path and runs it in the same prefix. If you skip that step, it prints the command to do it later:
   ```bash
   runemod-linux run ~/Downloads/"RuneMod Setup.exe"
   ```
3. Start **RuneMod (Linux)** from your application menu, or run the launcher script it printed.

The first RuneMod launch takes several minutes while the renderer downloads and preloads its game
cache and mods. That is normal.

---

## What the installer asks

Every question shows a detected default in brackets. Press Enter to accept it. Your answers are
saved to `~/.config/runemod-linux/config`, so re-running the installer reuses them.

| Prompt | Default | What it's for |
| --- | --- | --- |
| **Steam root** | `~/.steam/root` (also checks `~/.local/share/Steam` and the Flatpak Steam path) | Where Steam lives. Used to find Proton and `compatibilitytools.d`. |
| **Proton to base the fix on** | Proton Experimental, if installed | The Proton install that gets copied. Its exact version decides which Wine source is built. The installer lists the Valve Proton builds it found. |
| **compatibilitytools.d folder** | `<Steam root>/compatibilitytools.d` | Where the patched Proton copy goes. Steam also lists tools in this folder, but you don't need to select it in Steam. |
| **Name of the patched Proton copy** | `Proton-RuneMod-OnscreenChild` | Folder name inside `compatibilitytools.d`. Change it if you want to keep several builds. |
| **Wine prefix** | `~/Games/runemod` | The fake Windows drive where RuneLite and RuneMod are installed. Use a new, empty folder, or an existing RuneMod prefix (it will not be wiped). |
| **RuneLite install** | detected in the prefix, `C:\users\steamuser\AppData\Local\RuneLite` | If RuneLite is already there, the installer skips downloading the RuneLite installer. |
| **Container tool** | `podman` if present, else `docker` | Runs the build. |
| **Build folder** | `~/.cache/runemod-linux/build` | Wine source checkout and build output. Can be deleted after install. |
| **Launcher script location** | `~/.local/bin/runemod-linux` | The command that starts RuneMod. |
| **Desktop entry** | `~/.local/share/applications/runemod-linux.desktop` | Adds "RuneMod (Linux)" to your app menu. Answer no to skip. |
| **Desktop shortcut** | `~/Desktop/runemod-linux.desktop` (your Desktop folder, from `xdg-user-dir DESKTOP`) | Optional, default no. Puts a "RuneMod (Linux)" icon on your desktop, marked executable (and trusted on GNOME) so it starts on double-click. `--desktop-shortcut` or `--no-desktop-shortcut` answers it for `--yes` runs. |
| **Icon** | `~/.local/share/icons/hicolor/<size>/apps/runemod-linux.png` | Read from your own RuneMod install in the prefix (`RuneMod.exe`) at install time, not shipped here. Falls back to a generic game icon if RuneMod isn't installed yet; run `./install.sh` again afterwards to pick it up. Removed on uninstall. |
| **Use a prebuilt winex11.so?** | Only offered if your Proton is exactly the pinned build listed in `patches/manifest.json` | Skips the container build. The file is checked against its sha256, and refused if your Proton's files don't match the build it was made for. Building from source is always the default. |

Nothing outside these folders is changed. Your original Proton, your Steam library and any other
prefix are left alone.

---

## Using it

```bash
runemod-linux                # start RuneLite/RuneMod with the fix on
runemod-linux off            # same Proton copy, fix off (behaves like stock, for comparison)
runemod-linux noclip         # diagnostic: child window on, painting clip off
runemod-linux nod3d          # A/B test: fix on, Java2D D3D pipeline off (standard JVM flag)
runemod-linux debug          # fix on, plus Wine X11/Vulkan tracing (much bigger log)
runemod-linux run FILE.exe   # run any Windows installer/program in the RuneMod prefix
```

The launcher only sets environment variables (`WINEPREFIX`, `PROTONPATH`, `GAMEID`,
`WINE_X11_ONSCREEN_CHILD=1`) and calls `umu-run`, the same way you'd start any game outside Steam.

Logs: every launch writes a Proton log to its own folder in `~/.cache/runemod-linux/logs/` (the last 20 are kept).
RuneMod's own logs are in the prefix at
`drive_c/users/steamuser/.runemod/logs/`.

### Logging in with a Jagex account

RuneLite's normal Jagex-account login needs the Jagex Launcher, which isn't covered here. Options:

- Run the official Jagex Launcher in the same prefix (`runemod-linux run JagexLauncherInstaller.exe`)
  and launch RuneLite from it, or
- If you already use [Bolt](https://bolt.adamcake.com/) natively, RuneLite can read a
  `credentials.properties` file in `drive_c/users/steamuser/.runelite/`. That file is a
  **plain-text login token**: treat it like a password, and note that logging that session out
  in Bolt invalidates it.

---

## After a Proton update

The patched copy is frozen at the Proton version it was built from. Steam updating Proton
Experimental does **not** change it, so it keeps working, but it also doesn't get Proton's fixes.

To move to the new Proton:

```bash
./install.sh --rebuild
```

This re-detects your Proton version, fetches the matching Wine source, reapplies the patch,
rebuilds `winex11.so` and makes a fresh copy. Your prefix and RuneMod install are kept.

If the patch no longer applies to a much newer Proton, the build stops with a clear message
and your existing working copy is left in place. Keep using it, and check this repository for an
updated patch.

---

## Uninstall

```bash
./install.sh --uninstall
```

It lists what it will remove and asks first:

- the patched Proton copy in `compatibilitytools.d`
- the launcher script, menu entry and Desktop shortcut
- the build folder and `~/.config/runemod-linux/`
- the Wine prefix (asked separately, default **no**, because it holds RuneLite, RuneMod, your
  profiles and the ~5 GB renderer cache)

Your original Proton install is never touched, so nothing needs restoring.

---

## Troubleshooting

**Still flickers.** Check the fix is actually on. Look in the newest `steam-*.log`
under `~/.cache/runemod-linux/logs/` for these lines (all printed by the patch):

| Log line | Means |
| --- | --- |
| `HACK: WINE_X11_ONSCREEN_CHILD enabled` | The patched driver loaded and the variable is set. Missing: you're not on the patched copy (check `PROTONPATH` in the launcher) or the variable isn't set. |
| `HACK: reparenting client window ...` | The renderer was put inside RuneLite's window. Missing: RuneMod's renderer didn't start or didn't dock. |
| `HACK: foreign child ... -> ...` | Where the renderer was placed. |
| `HACK: foreign child ... clipped` | The sidebar clip was applied. |

**Launcher or RuneMod crashes with `NullPointerException` in `UnixDomainSockets.localAddress`,
or sits on "Starting..." forever.** You're on Proton-GE or proton-cachyos. Those are built on Wine
Staging, whose AF_UNIX socket support breaks Java 17's internal wakeup pipe. Use Valve's Proton
Experimental as the base.

**Build fails: "patch does not apply"** (the build script exits with code 6). Your Proton is
newer than the patch supports. Your
previous patched copy is still installed and usable. See [After a Proton update](#after-a-proton-update).

**Build fails pulling the container image.** Check your internet connection and that
`podman pull registry.gitlab.steamos.cloud/proton/steamrt4/sdk/x86_64` works on its own. For
rootless podman, make sure `/etc/subuid` and `/etc/subgid` have an entry for your user.

**Renderer is offset, or hovering highlights the wrong thing.** That was an early bug fixed in the
current patch. Rebuild with `./install.sh --rebuild` to make sure you have the latest patch.

**RuneLite sidebar flickers or is covered.** Same: fixed in the current patch, rebuild.

**`~/Games/runemod` path not found.** A literal `~` inside quotes (for example from a fish
`set -x WINEPREFIX "~/Games/runemod"`) isn't expanded by Wine. The launcher expands it, but use a
full path or `$HOME` if you run `umu-run` yourself.

**Wayland.** You need XWayland (KDE, GNOME and most compositors have it on by default). Don't set
`PROTON_ENABLE_WAYLAND=1`; the fix lives in the X11 driver.

**Renderer doesn't start after editing `Engine.ini`.** Revert your change and make sure the file
is writable. RuneMod's renderer needs to write its own config.

**`attachRmWindowToRL=false` (undocked mode).** Leaves the renderer as a separate, hidden window.
It isn't a usable workaround; keep the default (`true`).

**Want to build by hand.** The installer calls
`lib/build-winex11.sh --proton DIR --out DIR [--engine podman|docker] [--patch FILE]`.
It writes `winex11.so` and `manifest.json` (Proton version, Wine commit, sha256) to `--out`.
Copy your Proton folder, then replace only `files/lib/wine/x86_64-unix/winex11.so` in the copy.

**FPS drops briefly after a teleport.** Seen once after a POH teleport and it recovered; not
caused by the patch.

---

## FAQ

### Is this a ban risk?

The patch changes only how Wine shows an already-drawn window on your Linux desktop, the same kind
of thing your compositor does on Windows. It does not modify RuneLite, RuneMod, the OSRS client,
their memory, their files or their network traffic, and it adds no automation or input of any
kind. The installer never launches or interacts with the game.

That said: RuneMod is a third-party client, and whether any client is allowed is up to Jagex. This
project can't make guarantees about your account. RuneMod's own rules and Jagex's third-party
client guidelines are what apply.

### Why build from source instead of shipping a file?

Proton Experimental changes often. A `winex11.so` built for a different Proton can crash or
misbehave, so the installer builds against the exact Wine commit your Proton uses, inside Valve's
own build image. A prebuilt file is only used when your Proton exactly matches the build it was made
for, verified by checksum.

### Why not native Linux RuneLite?

RuneMod's client and renderer talk through Windows named shared memory and named events. A native
Linux Java process can't share those with a renderer running under Proton, so both have to run in
the same Proton prefix.

### Does this affect my other Steam games?

No. Only the separate copy of Proton has the patched file, and the patch does nothing unless
`WINE_X11_ONSCREEN_CHILD=1` is set, which only the RuneMod launcher does. You don't need to select
the copy for any game in Steam.

### Can I use gamescope or a Wine virtual desktop?

You don't need either any more. They didn't fix the flicker before and haven't been tested with the
patch.

---

## Licensing

The installer scripts in this folder are under the license in `LICENSES/` (see
[LICENSING.md](LICENSING.md)). The Wine patch and any `winex11.so` built from it are under the
**GNU LGPL 2.1 or later**, the same as Wine. [LICENSING.md](LICENSING.md) explains what that means
for you if you redistribute a built file.

This project is not affiliated with Jagex, RuneLite, RuneMod or Valve.
