#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# RuneMod on Linux: interactive installer.
#
# Sets up Windows RuneLite + RuneMod in a Proton prefix, run through umu-launcher, with a
# *copy* of Proton whose winex11.so carries the "onscreen child" patch that fixes RuneMod's
# renderer flicker. Your original Proton is never modified.
#
# What this script does NOT do: it never starts RuneLite or RuneMod, never sends input to
# them, and never edits client files. It only runs the official RuneLite and RuneMod Windows
# setup programs (you click through them) and writes a launcher you start yourself.
#
# Usage: ./install.sh [options]        (run ./install.sh --help for the list)
set -Eeuo pipefail

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="runemod-linux"
MARKER=".runemod-linux"
PINNED_PROTON="experimental-11.0-20261123b"
RUNELITE_URL_DEFAULT="https://github.com/runelite/launcher/releases/latest/download/RuneLiteSetup.exe"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
CONFIG_FILE_DEFAULT="$XDG_CONFIG_HOME/$APP/config"

# ---------------------------------------------------------------- options
ASSUME_YES=0
DRY_RUN=0
MODE=install
CONFIG_FILE="$CONFIG_FILE_DEFAULT"
OPT_STEAM_ROOT=""
OPT_PROTON_BASE=""
OPT_COMPAT_DIR=""
OPT_PROTON_NAME=""
OPT_PREFIX=""
OPT_BIN_DIR=""
OPT_ENGINE=""
OPT_WINEX11=""
OPT_MANIFEST=""
OPT_RUNELITE_SETUP=""
OPT_RUNEMOD_SETUP=""
OPT_SKIP_RUNELITE=0
OPT_SKIP_RUNEMOD=0
OPT_NO_DESKTOP=0
OPT_DESKTOP_SHORTCUT=""   # "", 1 (yes) or 0 (no)
OPT_FORCE=0
OPT_PURGE_PREFIX=0
OPT_BUILD_DIR=""

usage() {
  cat <<EOF
RuneMod on Linux installer $VERSION

Usage: ./install.sh [options]

Modes:
  (none)                 Interactive install (asks for every folder, Enter keeps the default)
  --uninstall            Remove what this installer created (asks before touching the prefix)
  --rebuild              Rebuild winex11.so for the current/selected Proton and refresh the
                         patched copy (e.g. after a Proton Experimental update). Keeps the prefix.
  --dry-run              Show every step and command without changing anything
  -y, --yes              Non-interactive: accept every default, skip steps that need a file
  -h, --help             This help
  --version              Print the installer version

Folders and choices (each skips its question):
  --steam-root DIR       Steam folder (contains steamapps/)
  --proton DIR           Proton to copy and patch (default: Proton - Experimental)
  --compat-dir DIR       Where the patched copy goes (default: <steam>/compatibilitytools.d)
  --name NAME            Folder name of the patched copy (default: Proton-RuneMod-OnscreenChild)
  --prefix DIR           Wine prefix for RuneLite (default: ~/Games/runemod)
  --bin-dir DIR          Where the 'runemod-linux' launcher goes (default: ~/.local/bin)
  --config FILE          Config file (default: $CONFIG_FILE_DEFAULT)
  --no-desktop           Don't create a menu entry
  --desktop-shortcut     Also put a RuneMod shortcut on your Desktop (asked otherwise; --yes means no)
  --no-desktop-shortcut  Don't put a shortcut on your Desktop

Patched driver:
  --engine podman|docker Container engine for building winex11.so (default: podman, else docker)
  --build-dir DIR        Build cache (default: ~/.cache/runemod-linux/build)
  --winex11 FILE         Use an already built winex11.so instead of building it.
  --manifest FILE        manifest.json that came with --winex11 (required with it)
  --force                Replace an existing patched copy with the same name

RuneLite / RuneMod setup programs:
  --runelite-setup FILE  Use this RuneLiteSetup.exe instead of downloading it
  --skip-runelite        Don't run the RuneLite setup
  --runemod-setup FILE   Path to "RuneMod Setup.exe" (from runemod.net)
  --skip-runemod         Don't run the RuneMod setup

Uninstall:
  --purge-prefix         With --uninstall: also delete the Wine prefix (your RuneLite
                         install, profiles and login inside it). Asked otherwise.
EOF
}

need_arg() { [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value"; }

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -y|--yes) ASSUME_YES=1 ;;
      --dry-run) DRY_RUN=1 ;;
      --uninstall) MODE=uninstall ;;
      --rebuild) MODE=rebuild ;;
      -h|--help) usage; exit 0 ;;
      --version) echo "$VERSION"; exit 0 ;;
      --steam-root) need_arg "$@"; OPT_STEAM_ROOT="$2"; shift ;;
      --proton) need_arg "$@"; OPT_PROTON_BASE="$2"; shift ;;
      --compat-dir) need_arg "$@"; OPT_COMPAT_DIR="$2"; shift ;;
      --name) need_arg "$@"; OPT_PROTON_NAME="$2"; shift ;;
      --prefix) need_arg "$@"; OPT_PREFIX="$2"; shift ;;
      --bin-dir) need_arg "$@"; OPT_BIN_DIR="$2"; shift ;;
      --config) need_arg "$@"; CONFIG_FILE="$2"; shift ;;
      --engine) need_arg "$@"; OPT_ENGINE="$2"; shift ;;
      --build-dir) need_arg "$@"; OPT_BUILD_DIR="$2"; shift ;;
      --winex11) need_arg "$@"; OPT_WINEX11="$2"; shift ;;
      --manifest) need_arg "$@"; OPT_MANIFEST="$2"; shift ;;
      --runelite-setup) need_arg "$@"; OPT_RUNELITE_SETUP="$2"; shift ;;
      --runemod-setup) need_arg "$@"; OPT_RUNEMOD_SETUP="$2"; shift ;;
      --skip-runelite) OPT_SKIP_RUNELITE=1 ;;
      --skip-runemod) OPT_SKIP_RUNEMOD=1 ;;
      --no-desktop) OPT_NO_DESKTOP=1 ;;
      --desktop-shortcut) OPT_DESKTOP_SHORTCUT=1 ;;
      --no-desktop-shortcut) OPT_DESKTOP_SHORTCUT=0 ;;
      --force) OPT_FORCE=1 ;;
      --purge-prefix) OPT_PURGE_PREFIX=1 ;;
      *) die "unknown option: $1 (see --help)" ;;
    esac
    shift
  done
  if [[ -n "$OPT_WINEX11" && -z "$OPT_MANIFEST" ]]; then
    die "--winex11 needs --manifest (the manifest.json built alongside it)"
  fi
  if [[ -n "$OPT_ENGINE" && "$OPT_ENGINE" != podman && "$OPT_ENGINE" != docker ]]; then
    die "--engine must be podman or docker"
  fi
}

# ---------------------------------------------------------------- output helpers
if [[ -t 1 ]]; then
  C_B=$'\e[1m'; C_G=$'\e[32m'; C_Y=$'\e[33m'; C_R=$'\e[31m'; C_C=$'\e[36m'; C_0=$'\e[0m'
else
  C_B=""; C_G=""; C_Y=""; C_R=""; C_C=""; C_0=""
fi
STEP=0
step()  { STEP=$((STEP + 1)); printf '\n%s== %d. %s%s\n' "$C_B" "$STEP" "$*" "$C_0"; }
info()  { printf '   %s\n' "$*"; }
ok()    { printf '   %sOK%s %s\n' "$C_G" "$C_0" "$*"; }
warn()  { printf '   %sWARNING%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
die()   { printf '%sERROR%s %s\n' "$C_R" "$C_0" "$*" >&2; exit 1; }
trap 'printf "%sERROR%s line %s: %s\n" "$C_R" "$C_0" "$LINENO" "$BASH_COMMAND" >&2' ERR

# Run a command, or only print it in --dry-run.
run() {
  if (( DRY_RUN )); then
    printf '   %s[dry-run]%s' "$C_C" "$C_0"; printf ' %q' "$@"; printf '\n'
  else
    "$@"
  fi
}

# Write stdin to a file (or show it in --dry-run).
write_file() {
  local dest="$1" mode="${2:-644}" content
  content="$(cat)"
  if (( DRY_RUN )); then
    printf '   %s[dry-run]%s would write %s (mode %s):\n' "$C_C" "$C_0" "$dest" "$mode"
    printf '%s\n' "$content" | sed 's/^/      | /'
    return 0
  fi
  mkdir -p "$(dirname "$dest")"
  printf '%s\n' "$content" > "$dest.tmp.$$"
  chmod "$mode" "$dest.tmp.$$"
  mv -f "$dest.tmp.$$" "$dest"
}

expand_path() {
  local p="$1"
  # shellcheck disable=SC2088  # literal "~/" is what we are matching
  case "$p" in
    "~") p="$HOME" ;;
    "~/"*) p="$HOME/${p#"~/"}" ;;
  esac
  # strip trailing slashes but keep "/"
  while [[ "$p" == */ && "$p" != / ]]; do p="${p%/}"; done
  printf '%s' "$p"
}

# ask VAR "question" "default"
# (locals are __-prefixed so they never shadow the caller's variable name)
ask() {
  local __var="$1" __q="$2" __def="${3:-}" __ans=""
  if (( ASSUME_YES )) || [[ ! -t 0 ]]; then
    printf '   %s: %s\n' "$__q" "${__def:-<none>}"
    printf -v "$__var" '%s' "$__def"
    return 0
  fi
  read -r -e -p "   $__q [${__def}]: " __ans || true
  printf -v "$__var" '%s' "${__ans:-$__def}"
}

ask_path() {
  local __pvar="$1" __val
  ask __val "$2" "${3:-}"
  printf -v "$__pvar" '%s' "$(expand_path "$__val")"
}

# confirm "question" default(y|n) -> 0 for yes
confirm() {
  local q="$1" def="${2:-y}" ans="" hint="[Y/n]"
  [[ "$def" == n ]] && hint="[y/N]"
  if (( ASSUME_YES )) || [[ ! -t 0 ]]; then
    printf '   %s %s %s\n' "$q" "$hint" "$def"
    [[ "$def" == y ]]; return
  fi
  read -r -p "   $q $hint " ans || true
  ans="${ans:-$def}"
  [[ "$ans" =~ ^[Yy] ]]
}

# choose VAR "question" default_index item...   (1-based; 0 = "other, type a path")
choose() {
  local __cvar="$1" __cq="$2" __cdef="$3"; shift 3
  local __i=1 __item __c
  for __item in "$@"; do printf '     %d) %s\n' "$__i" "$__item"; __i=$((__i + 1)); done
  printf '     0) Other (type a path)\n'
  ask __c "$__cq" "$__cdef"
  if [[ "$__c" =~ ^[0-9]+$ ]] && (( __c >= 1 && __c <= $# )); then
    printf -v "$__cvar" '%s' "${!__c}"
  elif [[ "$__c" == 0 ]]; then
    ask_path __c "Path" ""
    printf -v "$__cvar" '%s' "$__c"
  else
    printf -v "$__cvar" '%s' "$(expand_path "$__c")"
  fi
}

have() { command -v "$1" >/dev/null 2>&1; }

json_get() { # json_get key file   (flat string values only, good enough for manifest.json)
  tr -d '\n' < "$2" | grep -o "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -1 \
    | sed 's/.*:[[:space:]]*"\(.*\)"$/\1/'
}

proton_version() { # proton_version DIR -> second field of Proton's "version" file
  local v
  [[ -f "$1/version" ]] || return 1
  v="$(head -1 "$1/version")"
  v="${v%"${v##*[![:space:]]}"}"
  [[ "$v" == *" "* ]] && v="${v#* }"
  printf '%s' "$v"
}

find_winex11() { # path of x86_64-unix/winex11.so inside a Proton dir
  local d
  for d in files/lib/wine/x86_64-unix files/lib64/wine/x86_64-unix dist/lib/wine/x86_64-unix dist/lib64/wine/x86_64-unix; do
    [[ -f "$1/$d/winex11.so" ]] && { printf '%s' "$1/$d/winex11.so"; return 0; }
  done
  return 1
}

load_config() {
  # Previous answers become this run's defaults.
  if [[ -f "$CONFIG_FILE" ]]; then
    # shellcheck source=/dev/null
    source "$CONFIG_FILE"
    return 0
  fi
  return 1
}

# ---------------------------------------------------------------- install steps
preflight() {
  step "Checking this system"
  [[ "$(id -u)" -ne 0 ]] || die "don't run this as root; it installs into your home folder"
  [[ "$(uname -m)" == x86_64 ]] || die "only x86_64 is supported (RuneMod is a 64-bit Windows program)"
  (( DRY_RUN )) && info "Dry run: nothing will be changed."
  if load_config; then
    ok "found a previous install config ($CONFIG_FILE); its values are the defaults"
  fi
  local missing=()
  for c in curl sha256sum cp find sed grep; do have "$c" || missing+=("$c"); done
  (( ${#missing[@]} == 0 )) || die "missing tools: ${missing[*]}"
  if have umu-run; then
    ok "umu-run: $(command -v umu-run)"
  else
    warn "umu-run (umu-launcher) is not installed. It runs Proton outside Steam and is required."
    info "Install it, then run this script again:"
    info "  Arch / CachyOS:  sudo pacman -S umu-launcher"
    info "  Fedora:          sudo dnf install umu-launcher"
    info "  Others:          https://github.com/Open-Wine-Components/umu-launcher/releases"
    (( DRY_RUN )) || die "umu-run is required"
  fi
}

detect_steam() {
  step "Steam folder"
  local cands=() c r seen=" "
  for c in "$HOME/.steam/root" "$HOME/.steam/steam" "$HOME/.local/share/Steam" \
           "$HOME/.var/app/com.valvesoftware.Steam/data/Steam" "$HOME/snap/steam/common/.local/share/Steam"; do
    [[ -d "$c/steamapps" ]] || continue
    r="$(readlink -f "$c")"
    [[ "$seen" == *" $r "* ]] && continue
    seen+="$r "; cands+=("$r")
  done
  local def="${OPT_STEAM_ROOT:-${STEAM_ROOT:-}}"
  if [[ -n "$OPT_STEAM_ROOT" ]]; then
    STEAM_ROOT="$(expand_path "$OPT_STEAM_ROOT")"
  elif (( ${#cands[@]} == 0 )); then
    warn "no Steam folder found automatically"
    ask_path STEAM_ROOT "Steam folder (the one containing steamapps/)" "${def:-$HOME/.local/share/Steam}"
  elif (( ${#cands[@]} == 1 )) && [[ -z "$def" ]]; then
    info "Found: ${cands[0]}"
    ask_path STEAM_ROOT "Steam folder" "${cands[0]}"
  else
    local idx=1 i
    for i in "${!cands[@]}"; do [[ "${cands[$i]}" == "$def" ]] && idx=$((i + 1)); done
    choose STEAM_ROOT "Which Steam folder?" "$idx" "${cands[@]}"
  fi
  [[ -d "$STEAM_ROOT/steamapps" ]] || die "$STEAM_ROOT has no steamapps/ folder"
  ok "Steam: $STEAM_ROOT"
}

library_dirs() { # every Steam library's steamapps folder
  local vdf="$STEAM_ROOT/steamapps/libraryfolders.vdf" p seen=" "
  printf '%s\n' "$STEAM_ROOT/steamapps"
  [[ -f "$vdf" ]] || return 0
  while IFS= read -r p; do
    p="$(readlink -f "$p/steamapps" 2>/dev/null || true)"
    [[ -n "$p" && -d "$p" && "$seen" != *" $p "* ]] || continue
    seen+="$p "
    [[ "$p" == "$(readlink -f "$STEAM_ROOT/steamapps")" ]] || printf '%s\n' "$p"
  done < <(sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$vdf")
}

detect_proton() {
  step "Proton to copy and patch"
  info "Proton - Experimental is the tested base. Proton-GE and proton-cachyos are known NOT to"
  info "work with RuneLite (Java crashes on their AF_UNIX socket support)."
  local cands=() labels=() lib d v def_idx=1
  while IFS= read -r lib; do
    for d in "$lib/common/"Proton*; do
      [[ -f "$d/proton" && -f "$d/version" ]] || continue
      v="$(proton_version "$d")"
      cands+=("$d"); labels+=("$(basename "$d")  ($v)  $d")
      [[ "$(basename "$d")" == "Proton - Experimental" ]] && def_idx=${#cands[@]}
    done
  done < <(library_dirs)
  local prev="${OPT_PROTON_BASE:-${PROTON_BASE:-}}"
  if [[ -n "$OPT_PROTON_BASE" ]]; then
    PROTON_BASE="$(expand_path "$OPT_PROTON_BASE")"
  elif (( ${#cands[@]} == 0 )); then
    warn "no Proton found in your Steam libraries."
    info "In Steam: Library, search 'Proton Experimental', Install. Or type a path."
    ask_path PROTON_BASE "Proton folder" "$prev"
  else
    local i
    for i in "${!cands[@]}"; do [[ "${cands[$i]}" == "$prev" ]] && def_idx=$((i + 1)); done
    local pick
    choose pick "Which Proton?" "$def_idx" "${labels[@]}"
    PROTON_BASE="$pick"
    for i in "${!labels[@]}"; do [[ "${labels[$i]}" == "$pick" ]] && PROTON_BASE="${cands[$i]}"; done
  fi
  [[ -f "$PROTON_BASE/proton" ]] || die "$PROTON_BASE is not a Proton folder (no 'proton' script)"
  PROTON_VERSION="$(proton_version "$PROTON_BASE")" || die "$PROTON_BASE has no version file"
  STOCK_WINEX11="$(find_winex11 "$PROTON_BASE")" || die "can't find x86_64-unix/winex11.so in $PROTON_BASE"
  case "$PROTON_BASE" in
    */compatibilitytools.d/*) warn "this looks like a custom Proton build; only Valve's Proton Experimental is tested" ;;
  esac
  ok "Proton: $PROTON_BASE"
  ok "version: $PROTON_VERSION"
  [[ "$PROTON_VERSION" == *"$PINNED_PROTON"* ]] && ok "this is the exact build the patch was tested on"
  return 0
}

choose_target() {
  step "Patched Proton copy"
  info "A copy of the Proton above gets the patched winex11.so. The original stays untouched."
  ask_path COMPAT_DIR "Folder for the copy" "${OPT_COMPAT_DIR:-${COMPAT_DIR:-$STEAM_ROOT/compatibilitytools.d}}"
  local name
  if [[ -n "$OPT_PROTON_NAME" ]]; then name="$OPT_PROTON_NAME"
  else ask name "Name of the copy" "${PROTON_NAME:-Proton-RuneMod-OnscreenChild}"; fi
  [[ "$name" =~ ^[A-Za-z0-9._+-]+$ ]] || die "name may only contain letters, digits and . _ + -"
  PROTON_NAME="$name"
  PATCHED_PROTON="$COMPAT_DIR/$PROTON_NAME"
  [[ "$(readlink -f "$PATCHED_PROTON" 2>/dev/null || echo "$PATCHED_PROTON")" != "$(readlink -f "$PROTON_BASE")" ]] \
    || die "the copy can't be the same folder as the original Proton"
  if [[ -e "$PATCHED_PROTON" && ! -f "$PATCHED_PROTON/$MARKER" ]]; then
    die "$PATCHED_PROTON exists and was not made by this installer; pick another name"
  fi
  ok "copy: $PATCHED_PROTON"
}

choose_prefix() {
  step "Wine prefix for RuneLite"
  info "A Wine prefix is a fake Windows C: drive. RuneLite, RuneMod and your RuneLite profiles live in it."
  ask_path WINEPREFIX_DIR "Prefix folder" "${OPT_PREFIX:-${WINEPREFIX_DIR:-$HOME/Games/runemod}}"
  RUNELITE_DIR="$WINEPREFIX_DIR/drive_c/users/steamuser/AppData/Local/RuneLite"
  RUNELITE_EXE="$RUNELITE_DIR/RuneLite.exe"
  if [[ -d "$WINEPREFIX_DIR/drive_c" ]]; then
    ok "existing prefix found; it will be reused"
  else
    info "it will be created when the RuneLite setup runs"
  fi
  ask_path BIN_DIR "Folder for the 'runemod-linux' launcher command" "${OPT_BIN_DIR:-${BIN_DIR:-$HOME/.local/bin}}"
  LAUNCHER="$BIN_DIR/runemod-linux"
  LOG_DIR="${LOG_DIR:-$XDG_CACHE_HOME/$APP/logs}"
  ask_path LOG_DIR "Folder for launch logs" "$LOG_DIR"
  case ":$PATH:" in *":$BIN_DIR:"*) ;; *) warn "$BIN_DIR is not on your PATH; use the menu entry or the full path" ;; esac
}

# Produce $WINEX11_NEW and $WINEX11_MANIFEST: --winex11, the pinned prebuilt, or a build.
# Returns 6 when the patch doesn't apply to this Proton (caller may offer another Proton).
get_winex11() {
  step "Patched winex11.so"
  if [[ -n "$OPT_WINEX11" ]]; then
    WINEX11_NEW="$(expand_path "$OPT_WINEX11")"
    WINEX11_MANIFEST="$(expand_path "$OPT_MANIFEST")"
    info "using the supplied build: $WINEX11_NEW"
    verify_winex11
    return 0
  fi
  local pre_so="$SCRIPT_DIR/patches/winex11.so" pre_man="$SCRIPT_DIR/patches/manifest.json" pver
  if [[ -f "$pre_so" && -f "$pre_man" ]]; then
    pver="$(json_get proton_version "$pre_man")"; [[ "$pver" == *" "* ]] && pver="${pver#* }"
    if [[ "$pver" == "$PROTON_VERSION" ]]; then
      info "A prebuilt winex11.so for exactly this Proton ($pver) ships with the installer."
      info "Building from source is the default; the prebuilt file is sha256-checked if you use it."
      if confirm "Use the prebuilt file instead of building?" n; then
        WINEX11_NEW="$pre_so"; WINEX11_MANIFEST="$pre_man"
        verify_winex11
        return 0
      fi
    fi
  fi
  local build="$SCRIPT_DIR/lib/build-winex11.sh" engine="${OPT_ENGINE:-${ENGINE:-}}" def_engine=""
  [[ -f "$build" ]] || die "build script not found: $build (or pass --winex11 FILE --manifest FILE)"
  if have podman; then def_engine=podman; elif have docker; then def_engine=docker; fi
  if [[ -z "$OPT_ENGINE" ]]; then
    ask engine "Container tool for the build (podman or docker)" "${engine:-${def_engine:-podman}}"
  fi
  [[ "$engine" == podman || "$engine" == docker ]] || die "container tool must be podman or docker"
  if ! have "$engine"; then
    warn "$engine is not installed. Building the patched driver needs podman (recommended) or docker."
    info "  Arch / CachyOS: sudo pacman -S podman     Fedora: sudo dnf install podman"
    (( DRY_RUN )) || die "no container engine"
  fi
  ENGINE="$engine"
  if [[ -n "$OPT_BUILD_DIR" ]]; then BUILD_DIR="$(expand_path "$OPT_BUILD_DIR")"
  else ask_path BUILD_DIR "Build folder (Wine source and build output)" "${BUILD_DIR:-$XDG_CACHE_HOME/$APP/build}"; fi
  local key out rc=0
  key="$(printf '%s' "$PROTON_VERSION" | tr -c 'A-Za-z0-9._-' '_')"
  out="$BUILD_DIR/out/$key"
  info "Building winex11.so for $PROTON_VERSION with $engine. The first build downloads"
  info "Valve's build image (a few GB) and the Wine source; expect 10-30 minutes."
  confirm "Start the build?" y || die "stopped. Re-run when ready, or pass --winex11/--manifest."
  # build-winex11.sh wants an empty or missing --out; clear a previous build for this Proton
  run rm -rf -- "$out"
  run mkdir -p "$(dirname -- "$out")"
  local patch pargs=()
  for patch in "$SCRIPT_DIR/patches/T5-onscreen-child.patch" "$SCRIPT_DIR"/patches/*.patch; do
    [[ -f "$patch" ]] && { pargs=(--patch "$patch"); break; }
  done
  run bash "$build" --proton "$PROTON_BASE" --out "$out" --engine "$engine" --work "$BUILD_DIR" "${pargs[@]}" || rc=$?
  case "$rc" in
    0) ;;
    6) warn "the patch does not apply to $PROTON_VERSION (this Proton is newer than the patch)."
       info "Pick an older Proton (Proton - Experimental's 'previous' branch, or the pinned"
       info "$PINNED_PROTON) or check the repository for an updated patch."
       return 6 ;;
    3) die "the build is missing a tool or the container engine isn't usable (see above)" ;;
    4) die "couldn't work out which Wine source this Proton uses; only Valve's Proton builds are supported" ;;
    5) die "downloading the Wine source or build image failed; check your connection and retry" ;;
    7) die "the build failed (see above). Build files are in $BUILD_DIR" ;;
    8) die "the built driver failed its checks against your stock winex11.so; not installing it" ;;
    *) die "build script failed (exit $rc)" ;;
  esac
  WINEX11_NEW="$out/winex11.so"
  WINEX11_MANIFEST="$out/manifest.json"
  if (( DRY_RUN )) && [[ ! -f "$WINEX11_NEW" ]]; then
    info "(dry run: skipping checks of the not-yet-built winex11.so)"
    return 0
  fi
  verify_winex11
}

# Pick Proton, then get a driver for it; on "patch doesn't apply" offer another Proton.
proton_and_driver() {
  local rc
  while :; do
    rc=0
    get_winex11 || rc=$?
    (( rc == 0 )) && return 0
    (( rc == 6 )) || exit "$rc"
    if (( ASSUME_YES )) || [[ -n "$OPT_PROTON_BASE" ]] || ! confirm "Choose a different Proton?" y; then
      die "no compatible Proton; nothing was installed"
    fi
    PROTON_BASE=""
    detect_proton
  done
}

verify_winex11() {
  [[ -f "$WINEX11_NEW" ]] || die "missing $WINEX11_NEW"
  [[ -f "$WINEX11_MANIFEST" ]] || die "missing $WINEX11_MANIFEST"
  local want got mver stock_want stock_got
  head -c 4 "$WINEX11_NEW" | grep -q $'\x7fELF' || die "$WINEX11_NEW is not an ELF library"
  want="$(json_get winex11_sha256 "$WINEX11_MANIFEST")"
  got="$(sha256sum "$WINEX11_NEW" | cut -d' ' -f1)"
  [[ -n "$want" ]] || die "manifest has no winex11_sha256"
  [[ "$want" == "$got" ]] || die "winex11.so checksum does not match its manifest (file damaged or swapped)"
  ok "checksum matches manifest ($got)"
  mver="$(json_get proton_version "$WINEX11_MANIFEST")"
  mver="${mver%"${mver##*[![:space:]]}"}"
  [[ "$mver" == *" "* ]] && mver="${mver#* }"
  if [[ "$mver" != "$PROTON_VERSION" ]]; then
    die "this winex11.so was built for Proton '$mver' but the chosen Proton is '$PROTON_VERSION'. A mismatched driver can crash Wine. Build it for your Proton instead (drop --winex11)."
  fi
  ok "built for this exact Proton ($mver)"
  stock_want="$(json_get stock_winex11_sha256 "$WINEX11_MANIFEST")"
  if [[ -n "$stock_want" ]]; then
    stock_got="$(sha256sum "$STOCK_WINEX11" | cut -d' ' -f1)"
    [[ "$stock_want" == "$stock_got" ]] \
      || die "your Proton's own winex11.so differs from the one this build was made against; rebuild for your Proton"
    ok "your Proton's stock winex11.so matches the build's base"
  fi
  if tr -d '\n' < "$WINEX11_MANIFEST" | grep -q '"supported"[[:space:]]*:[[:space:]]*false'; then
    warn "this winex11.so was built outside Valve's build image (a test build, not supported)."
    confirm "Install it anyway?" n || die "not installing a test build"
  fi
  WINE_COMMIT="$(json_get wine_commit "$WINEX11_MANIFEST")"
}

install_proton_copy() {
  step "Installing the patched Proton copy"
  local replace=0
  if [[ -f "$PATCHED_PROTON/$MARKER" ]]; then
    info "an earlier copy exists ($(proton_version "$PATCHED_PROTON" 2>/dev/null || echo unknown version))"
    if (( OPT_FORCE )) || [[ "$MODE" == rebuild ]] || confirm "Replace it with a fresh copy?" y; then
      replace=1
    else
      info "kept the existing copy"; return 0
    fi
  fi
  local need have_kb partial="$PATCHED_PROTON.partial"
  need="$(du -sk "$PROTON_BASE" | cut -f1)"
  run mkdir -p "$COMPAT_DIR"
  have_kb="$(df -Pk "$COMPAT_DIR" 2>/dev/null | awk 'NR==2{print $4}')" || have_kb=""
  if [[ "$have_kb" =~ ^[0-9]+$ ]] && (( have_kb < need + 102400 )); then
    die "not enough space in $COMPAT_DIR: need about $((need / 1024)) MB"
  fi
  if [[ -e "$partial" ]]; then
    [[ -f "$partial/$MARKER" || ! -e "$partial/proton" ]] || die "$partial exists and isn't ours; remove it"
    run rm -rf -- "$partial"
  fi
  info "copying $((need / 1024)) MB (uses reflinks on btrfs/xfs, so usually instant)"
  run cp -a --reflink=auto "$PROTON_BASE" "$partial"
  # mark it ours straight away so an interrupted copy can be cleaned up safely
  run touch "$partial/$MARKER"
  local rel="${STOCK_WINEX11#"$PROTON_BASE"/}"
  run cp -f "$partial/$rel" "$partial/$rel.stock"
  run install -m 755 "$WINEX11_NEW" "$partial/$rel"
  if have strip; then
    run strip --strip-debug "$partial/$rel"
  else
    warn "'strip' (binutils) not found; installing winex11.so with its debug info (works, just bigger)"
  fi
  run cp -f "$WINEX11_MANIFEST" "$partial/runemod-winex11-manifest.json"
  write_file "$partial/$MARKER" 644 <<EOM
Created by runemod-linux install.sh $VERSION on $(date -u +%Y-%m-%dT%H:%M:%SZ)
base=$PROTON_BASE
base_version=$PROTON_VERSION
wine_commit=${WINE_COMMIT:-unknown}
replaced=$rel (original kept as $rel.stock)
EOM
  # Lets Steam list it too (optional). umu uses it via PROTONPATH either way.
  write_file "$partial/compatibilitytool.vdf" 644 <<EOM
"compatibilitytools"
{
  "compat_tools"
  {
    "$PROTON_NAME"
    {
      "install_path" "."
      "display_name" "$PROTON_NAME (RuneMod onscreen child)"
      "from_oslist" "windows"
      "to_oslist" "linux"
    }
  }
}
EOM
  # Only now, with a complete new copy, remove the old one.
  (( replace )) && safe_rm_marked "$PATCHED_PROTON"
  run mv -- "$partial" "$PATCHED_PROTON"
  ok "installed $PATCHED_PROTON"
}

safe_rm_marked() {
  local d="$1"
  [[ -n "$d" && "$d" != / && "$d" != "$HOME" ]] || die "refusing to delete '$d'"
  [[ -f "$d/$MARKER" ]] || die "refusing to delete $d: it was not created by this installer"
  run rm -rf -- "$d"
}

umu_env() { # print the env assignments used to run things in the prefix
  printf '%s\n' "WINEPREFIX=$WINEPREFIX_DIR" "GAMEID=umu-default" "PROTONPATH=$PATCHED_PROTON"
}

run_in_prefix() {
  local envs=()
  mapfile -t envs < <(umu_env)
  run mkdir -p "$WINEPREFIX_DIR"
  run env "${envs[@]}" umu-run "$@"
}

install_runelite() {
  step "RuneLite (Windows version, inside the prefix)"
  if [[ -f "$RUNELITE_EXE" ]]; then
    ok "already installed: $RUNELITE_EXE"
    confirm "Run the RuneLite setup again anyway?" n || return 0
  fi
  if (( OPT_SKIP_RUNELITE )); then info "skipped (--skip-runelite)"; return 0; fi
  local setup="${OPT_RUNELITE_SETUP:+$(expand_path "$OPT_RUNELITE_SETUP")}"
  if [[ -z "$setup" ]]; then
    local dl="$XDG_CACHE_HOME/$APP/RuneLiteSetup.exe"
    info "The official installer comes from RuneLite's GitHub releases:"
    info "  $RUNELITE_URL_DEFAULT"
    if confirm "Download it?" y; then
      run mkdir -p "$(dirname "$dl")"
      run curl -fL --proto '=https' --retry 3 -o "$dl" "$RUNELITE_URL_DEFAULT" || die "download failed"
      setup="$dl"
    else
      ask_path setup "Path to a RuneLiteSetup.exe you downloaded" ""
    fi
  fi
  (( DRY_RUN )) || [[ -f "$setup" ]] || die "not found: $setup"
  info "The RuneLite setup window opens now. Click through it with the defaults."
  info "${C_B}On the last page, UNTICK 'Launch RuneLite'${C_0} and press Finish."
  info "(The first run also sets up the prefix and Steam runtime; it can take a few minutes.)"
  confirm "Ready?" y || { info "skipped"; return 0; }
  run_in_prefix "$setup" || warn "the RuneLite setup exited with an error"
  if (( ! DRY_RUN )); then
    if [[ -f "$RUNELITE_EXE" ]]; then ok "RuneLite installed"
    else warn "RuneLite.exe not found at $RUNELITE_EXE; if you installed elsewhere, edit RUNELITE_EXE in $CONFIG_FILE"; fi
  fi
}

# RuneMod's setup leaves RuneLite_WithoutRuneMod.exe in the RuneLite folder and creates
# AppData/Local/RuneMod (renderer) and ~/.runemod in the prefix. Any of them counts.
runemod_marker() {
  local u="$WINEPREFIX_DIR/drive_c/users/steamuser" f
  for f in "$RUNELITE_DIR/RuneMod.jar" "$RUNELITE_DIR/RuneLite_WithoutRuneMod.exe" "$u/AppData/Local/RuneMod" "$u/.runemod"; do
    [[ -e "$f" ]] && { printf '%s' "$f"; return 0; }
  done
  return 1
}

install_runemod() {
  step "RuneMod"
  local found=""
  if found="$(runemod_marker)"; then
    ok "RuneMod already installed ($found)"
    confirm "Run the RuneMod setup again anyway?" n || return 0
  fi
  if (( OPT_SKIP_RUNEMOD )); then
    info "skipped (--skip-runemod). Later:  $LAUNCHER run ~/Downloads/\"RuneMod Setup.exe\""
    return 0
  fi
  info "RuneMod's Windows installer ('RuneMod Setup.exe') comes from https://runemod.net"
  info "(you need your own access). This script does not download it for you."
  local setup="${OPT_RUNEMOD_SETUP:+$(expand_path "$OPT_RUNEMOD_SETUP")}" guess=""
  if [[ -z "$setup" ]]; then
    for guess in "$HOME/Downloads/RuneMod Setup.exe" "$HOME/Downloads/RuneModSetup.exe" ""; do
      [[ -z "$guess" || -f "$guess" ]] && break
    done
    ask_path setup "Path to RuneMod Setup.exe (leave empty to skip)" "$guess"
  fi
  if [[ -z "$setup" ]]; then
    info "skipped. When you have it, run:  $LAUNCHER run ~/Downloads/\"RuneMod Setup.exe\""
    return 0
  fi
  (( DRY_RUN )) || [[ -f "$setup" ]] || die "not found: $setup"
  info "The RuneMod setup opens now. Click through it; if it offers to launch RuneMod at the end, untick that."
  confirm "Ready?" y || { info "skipped"; return 0; }
  run_in_prefix "$setup" || warn "the RuneMod setup exited with an error"
  if (( ! DRY_RUN )); then
    if found="$(runemod_marker)"; then ok "RuneMod installed ($found)"
    else warn "no RuneMod files found in the prefix; did the setup finish?"; fi
  fi
}

write_config() {
  step "Saving settings"
  write_file "$CONFIG_FILE" 644 <<EOF
# runemod-linux config, written by install.sh $VERSION on $(date -u +%Y-%m-%dT%H:%M:%SZ)
# Read by the 'runemod-linux' launcher and by install.sh (as defaults). Bash syntax.
STEAM_ROOT=$(printf '%q' "$STEAM_ROOT")
PROTON_BASE=$(printf '%q' "$PROTON_BASE")
PROTON_VERSION=$(printf '%q' "$PROTON_VERSION")
COMPAT_DIR=$(printf '%q' "$COMPAT_DIR")
PROTON_NAME=$(printf '%q' "$PROTON_NAME")
PATCHED_PROTON=$(printf '%q' "$PATCHED_PROTON")
WINEPREFIX_DIR=$(printf '%q' "$WINEPREFIX_DIR")
RUNELITE_EXE=$(printf '%q' "$RUNELITE_EXE")
BIN_DIR=$(printf '%q' "$BIN_DIR")
LAUNCHER=$(printf '%q' "$LAUNCHER")
LOG_DIR=$(printf '%q' "$LOG_DIR")
DESKTOP_FILE=$(printf '%q' "${DESKTOP_FILE:-}")
DESKTOP_SHORTCUT=$(printf '%q' "${DESKTOP_SHORTCUT:-}")
ICON_FILES=(${ICON_FILES[@]+$(printf '%q ' "${ICON_FILES[@]}")})
ENGINE=$(printf '%q' "${ENGINE:-}")
BUILD_DIR=$(printf '%q' "${BUILD_DIR:-}")
# Optional: a command to wrap the game in, e.g. WRAPPER=(gamescope -W 2560 -H 1440 -f --)
WRAPPER=(${WRAPPER[@]+$(printf '%q ' "${WRAPPER[@]}")})
# Extra environment for the game, e.g. EXTRA_ENV=(DXVK_HUD=fps)
EXTRA_ENV=(${EXTRA_ENV[@]+$(printf '%q ' "${EXTRA_ENV[@]}")})
EOF
  ok "$CONFIG_FILE"
}

write_launcher() {
  step "Launcher command"
  write_file "$LAUNCHER" 755 <<'EOF2'
#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# runemod-linux: start RuneLite/RuneMod with the patched Proton. Made by install.sh.
#   runemod-linux              fix ON: renderer is a real onscreen X child (normal use)
#   runemod-linux off          same Proton copy with the fix OFF (behaves like stock Proton)
#   runemod-linux noclip       diagnostic: fix on, but parent painting is not clipped
#   runemod-linux nod3d        A/B test: fix on + Java2D D3D pipeline off (standard JVM flag)
#   runemod-linux debug        fix on + Wine x11/vulkan tracing in the Proton log (big log)
#   runemod-linux run FILE.exe [args]   run another Windows program/installer in the prefix
# It only sets environment variables and calls umu-run. It never sends input to the game.
# Settings: ~/.config/runemod-linux/config   Logs: one folder per launch under LOG_DIR.
set -euo pipefail
CONFIG="${RUNEMOD_LINUX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/runemod-linux/config}"
[ -f "$CONFIG" ] || { echo "config not found: $CONFIG (run install.sh)"; exit 1; }
WRAPPER=(); EXTRA_ENV=()
# shellcheck source=/dev/null
source "$CONFIG"
MODE="${1:-on}"
[ $# -gt 0 ] && shift
case "$WINEPREFIX_DIR" in "~"/*) WINEPREFIX_DIR="$HOME/${WINEPREFIX_DIR#\~/}" ;; esac
[ -d "$PATCHED_PROTON" ] || { echo "patched Proton not found: $PATCHED_PROTON (run install.sh)"; exit 1; }
command -v umu-run >/dev/null || { echo "umu-run not found; install umu-launcher"; exit 1; }
export WINEPREFIX="$WINEPREFIX_DIR" GAMEID="${GAMEID:-umu-default}" PROTONPATH="$PATCHED_PROTON"
unset WINE_X11_ONSCREEN_CHILD WINE_X11_ONSCREEN_CHILD_NOCLIP
TARGET=("$RUNELITE_EXE")
case "$MODE" in
  on)     export WINE_X11_ONSCREEN_CHILD=1 ;;
  off)    ;;
  noclip) export WINE_X11_ONSCREEN_CHILD=1 WINE_X11_ONSCREEN_CHILD_NOCLIP=1 ;;
  nod3d)  export WINE_X11_ONSCREEN_CHILD=1 JAVA_TOOL_OPTIONS="-Dsun.java2d.d3d=false" ;;
  debug)  export WINE_X11_ONSCREEN_CHILD=1 WINEDEBUG="+x11drv,warn+vulkan" ;;
  run)    [ $# -ge 1 ] || { echo "usage: runemod-linux run FILE.exe [args]"; exit 1; }
          [ -f "$1" ] || { echo "not found: $1"; exit 1; }
          EXE="$(readlink -f "$1")"; shift
          export WINE_X11_ONSCREEN_CHILD=1
          echo "Running $EXE in $WINEPREFIX"
          exec umu-run "$EXE" "$@" ;;
  -h|--help) sed -n 3,10p "$0"; exit 0 ;;
  *) sed -n 3,10p "$0"; exit 1 ;;
esac
[ -f "$RUNELITE_EXE" ] || { echo "RuneLite.exe not found: $RUNELITE_EXE (run install.sh)"; exit 1; }
RUN_LOG="$LOG_DIR/$(date +%Y%m%d-%H%M%S)-$MODE"
mkdir -p "$RUN_LOG"
export PROTON_LOG=1 PROTON_LOG_DIR="$RUN_LOG"
echo "Mode: $MODE   Proton: $PATCHED_PROTON   Logs: $RUN_LOG"
env ${EXTRA_ENV[@]+"${EXTRA_ENV[@]}"} ${WRAPPER[@]+"${WRAPPER[@]}"} umu-run "${TARGET[@]}" > "$RUN_LOG/umu-stdout.txt" 2>&1 || true
cp -f "$WINEPREFIX/drive_c/users/steamuser/.runemod/logs/"RM_*_log.txt "$RUN_LOG/" 2>/dev/null || true
LOG="$(find "$RUN_LOG" -maxdepth 1 -name 'steam-*.log' -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-)"
if [ -n "$LOG" ]; then
  echo "== fix active in:      $(grep -c 'WINE_X11_ONSCREEN_CHILD enabled' "$LOG" || true) process(es)"
  echo "== renderer placement:"; grep -h 'HACK: foreign child.*->' "$LOG" | sed 's/^.*HACK: //' | tail -3 || true
  echo "== renderer clipping:";  grep -hE 'HACK: foreign child .*(clipped|unclipped)' "$LOG" | sed 's/^.*HACK: //' | tail -3 || true
  echo "== X errors / crashes:"; grep -iE 'X protocol error|BadWindow|BadMatch|page fault|Unhandled exception' "$LOG" | head -10 || true
fi
# keep the last 20 launch logs
find "$LOG_DIR" -mindepth 1 -maxdepth 1 -type d -printf '%T@ %p\n' | sort -rn | tail -n +21 | cut -d' ' -f2- \
  | while IFS= read -r old; do rm -rf -- "$old"; done
EOF2
  ok "$LAUNCHER"
}

desktop_entry() {
  local exec_q
  exec_q="$(printf '%s' "$LAUNCHER" | sed 's/["`$\\]/\\&/g')"
  cat <<EOF
[Desktop Entry]
Type=Application
Name=RuneMod (Linux)
Comment=RuneLite with RuneMod through Proton, with the flicker fix
Exec="$exec_q"
Icon=${ICON_NAME:-applications-games}
Terminal=false
Categories=Game;
Actions=FixOff;
X-RuneMod-Linux=true

[Desktop Action FixOff]
Name=Start with the flicker fix off
Exec="$exec_q" off
EOF
}

desktop_dir() {
  local d=""
  if have xdg-user-dir; then d="$(xdg-user-dir DESKTOP 2>/dev/null || true)"; fi
  # xdg-user-dir falls back to $HOME when no Desktop folder is set; treat that as none
  [[ -z "$d" || "$d" == "$HOME" || "$d" == "$HOME/" ]] && d="$HOME/Desktop"
  printf '%s' "$d"
}

is_ours_desktop() { [[ -f "$1" ]] && grep -q '^X-RuneMod-Linux=true' "$1"; }

# Find RuneMod's own icon in the user's prefix (never shipped in this repository: it is
# RuneMod's asset) and install it as the "runemod-linux" theme icon. Sets ICON_NAME.
install_icon() {
  step "Icon"
  ICON_NAME="applications-games"
  local u="$WINEPREFIX_DIR/drive_c/users/steamuser" src="" f tmp size
  local cands=("$u/.runemod/application/windows/RuneMod.exe"
               "$u/.runemod/application/windows/RuneMod/Binaries/Win64/RuneMod-Win64-Shipping.exe")
  while IFS= read -r f; do cands+=("$f"); done < <(
    { find "$u/.runemod" "$u/AppData/Local/RuneMod" -maxdepth 6 -iname '*.ico' 2>/dev/null || true; } | sort)
  for f in "${cands[@]}"; do [[ -f "$f" ]] && { src="$f"; break; }; done
  if [[ -z "$src" ]]; then
    warn "RuneMod's icon wasn't found in the prefix (is RuneMod installed?); using a generic game icon."
    info "Run ./install.sh again after installing RuneMod to pick up its icon."
    return 0
  fi
  if ! have python3; then
    warn "python3 is needed to read the icon from $src; using a generic game icon."
    return 0
  fi
  tmp="$(mktemp -d)"
  if ! size="$(python3 -I "$SCRIPT_DIR/lib/extract-icon.py" "$src" "$tmp/icon.png" 2>/dev/null)"; then
    rm -rf -- "$tmp"
    warn "couldn't extract an icon from $src; using a generic game icon."
    return 0
  fi
  info "RuneMod icon: $size from $src"
  local hicolor="$XDG_DATA_HOME/icons/hicolor" sz conv=""
  if have magick; then conv=magick; elif have convert; then conv=convert; fi
  ICON_FILES=()
  local dest="$hicolor/$size/apps/$APP.png"
  run mkdir -p "$(dirname "$dest")"
  run install -m 644 "$tmp/icon.png" "$dest"
  ICON_FILES+=("$dest")
  if [[ -n "$conv" ]]; then
    for sz in 128 64 48 32; do
      [[ "${size%%x*}" -gt "$sz" ]] || continue
      dest="$hicolor/${sz}x${sz}/apps/$APP.png"
      run mkdir -p "$(dirname "$dest")"
      run "$conv" "$tmp/icon.png" -resize "${sz}x${sz}" "$dest"
      ICON_FILES+=("$dest")
    done
  fi
  rm -rf -- "$tmp"
  if have gtk-update-icon-cache && [[ -f "$hicolor/index.theme" ]]; then
    run gtk-update-icon-cache -q -t "$hicolor" >/dev/null 2>&1 || true
  fi
  ICON_NAME="$APP"
  ok "installed as the '$APP' icon (${#ICON_FILES[@]} size(s))"
}

write_desktop() {
  if (( ! OPT_NO_DESKTOP )) || [[ "$OPT_DESKTOP_SHORTCUT" != 0 ]]; then install_icon; fi
  step "Menu entry"
  if (( OPT_NO_DESKTOP )); then info "skipped (--no-desktop)"; DESKTOP_FILE=""
  elif ! confirm "Add 'RuneMod (Linux)' to your application menu?" y; then DESKTOP_FILE=""
  else
    local apps="$XDG_DATA_HOME/applications"
    DESKTOP_FILE="$apps/$APP.desktop"
    desktop_entry | write_file "$DESKTOP_FILE" 644
    if have update-desktop-database; then run update-desktop-database "$apps" >/dev/null 2>&1 || true; fi
    ok "$DESKTOP_FILE"
  fi

  step "Desktop shortcut"
  local want="$OPT_DESKTOP_SHORTCUT" def=n ddir
  is_ours_desktop "${DESKTOP_SHORTCUT:-}" && def=y   # there was one from a previous install
  if [[ -z "$want" ]]; then
    if confirm "Also put a 'RuneMod (Linux)' shortcut on your Desktop?" "$def"; then want=1; else want=0; fi
  fi
  if [[ "$want" != 1 ]]; then
    if is_ours_desktop "${DESKTOP_SHORTCUT:-}"; then
      run rm -f -- "$DESKTOP_SHORTCUT"; ok "removed old shortcut $DESKTOP_SHORTCUT"
    fi
    DESKTOP_SHORTCUT=""; info "no Desktop shortcut"; return 0
  fi
  ddir="$(desktop_dir)"
  if [[ ! -d "$ddir" ]]; then
    warn "no Desktop folder at $ddir; skipping the shortcut"; DESKTOP_SHORTCUT=""; return 0
  fi
  DESKTOP_SHORTCUT="$ddir/$APP.desktop"
  if [[ -e "$DESKTOP_SHORTCUT" ]] && ! is_ours_desktop "$DESKTOP_SHORTCUT"; then
    warn "$DESKTOP_SHORTCUT exists and isn't ours; left alone"; DESKTOP_SHORTCUT=""; return 0
  fi
  # Executable bit: KDE Plasma and most file managers only launch executable .desktop files.
  desktop_entry | write_file "$DESKTOP_SHORTCUT" 755
  # GNOME (Nautilus / desktop-icons extension) also wants the file marked trusted.
  if have gio; then run gio set "$DESKTOP_SHORTCUT" metadata::trusted true >/dev/null 2>&1 || true; fi
  ok "$DESKTOP_SHORTCUT"
}

summary() {
  step "Done"
  (( DRY_RUN )) && { info "Dry run finished; nothing was changed."; return 0; }
  info "Start RuneMod from the menu ('RuneMod (Linux)') or run:  $LAUNCHER"
  info "Compare against stock behaviour with:                   $LAUNCHER off"
  info "Settings: $CONFIG_FILE     Logs: $LOG_DIR"
  info "After a Proton update: the copy keeps working (it doesn't auto-update). To move to a"
  info "newer Proton, update it in Steam and run ./install.sh again; it rebuilds the driver."
  info "Remove everything with: ./install.sh --uninstall"
  [[ -f "$RUNELITE_EXE" ]] || warn "RuneLite isn't installed in the prefix yet; run ./install.sh again"
}

do_install() {
  printf '%sRuneMod on Linux installer %s%s\n' "$C_B" "$VERSION" "$C_0"
  info "Nothing is changed until each step says so. Press Enter to accept [defaults]."
  preflight
  detect_steam
  detect_proton
  choose_target
  choose_prefix
  proton_and_driver
  install_proton_copy
  install_runelite
  install_runemod
  write_launcher
  write_desktop
  write_config
  summary
}

do_rebuild() {
  printf '%sRuneMod on Linux: rebuild the patched Proton%s\n' "$C_B" "$C_0"
  load_config || die "no config at $CONFIG_FILE; run ./install.sh first"
  info "Rebuilds winex11.so for the Proton you pick (default: the one used before, now at"
  info "whatever version Steam updated it to) and refreshes the copy. Prefix and RuneMod are kept."
  (( DRY_RUN )) && info "Dry run: nothing will be changed."
  local old_version="${PROTON_VERSION:-}"
  preflight
  detect_steam
  detect_proton
  [[ -n "$old_version" ]] && info "previous build was for: $old_version"
  COMPAT_DIR="${OPT_COMPAT_DIR:+$(expand_path "$OPT_COMPAT_DIR")}"; COMPAT_DIR="${COMPAT_DIR:-$(dirname "$PATCHED_PROTON")}"
  PROTON_NAME="${OPT_PROTON_NAME:-$PROTON_NAME}"
  PATCHED_PROTON="$COMPAT_DIR/$PROTON_NAME"
  if [[ -e "$PATCHED_PROTON" && ! -f "$PATCHED_PROTON/$MARKER" ]]; then
    die "$PATCHED_PROTON exists and was not made by this installer"
  fi
  # the build runs before the old copy is touched, so a failed build leaves it working
  proton_and_driver
  install_proton_copy
  write_launcher
  write_config
  step "Done"
  (( DRY_RUN )) && { info "Dry run finished; nothing was changed."; return 0; }
  ok "patched Proton now based on $PROTON_VERSION. Start as usual: $LAUNCHER"
}

# ---------------------------------------------------------------- uninstall
do_uninstall() {
  printf '%sRuneMod on Linux: uninstall%s\n' "$C_B" "$C_0"
  load_config || die "no config at $CONFIG_FILE, so nothing to uninstall (or pass --config FILE)"
  (( DRY_RUN )) && info "Dry run: nothing will be changed."
  step "Removing installed files"
  if [[ -n "${PATCHED_PROTON:-}" && -d "$PATCHED_PROTON" ]]; then
    if [[ -f "$PATCHED_PROTON/$MARKER" ]]; then
      confirm "Delete the patched Proton copy $PATCHED_PROTON?" y && safe_rm_marked "$PATCHED_PROTON"
    else
      warn "$PATCHED_PROTON has no installer marker; left alone"
    fi
  fi
  if [[ -n "${LAUNCHER:-}" && -f "$LAUNCHER" ]]; then
    if grep -q 'Made by install.sh' "$LAUNCHER"; then run rm -f -- "$LAUNCHER"; ok "removed $LAUNCHER"
    else warn "$LAUNCHER wasn't made by this installer; left alone"; fi
  fi
  if [[ -n "${DESKTOP_FILE:-}" && -f "$DESKTOP_FILE" ]]; then
    run rm -f -- "$DESKTOP_FILE"; ok "removed $DESKTOP_FILE"
  fi
  local icon
  for icon in ${ICON_FILES[@]+"${ICON_FILES[@]}"}; do
    case "$icon" in
      */icons/hicolor/*/apps/"$APP".png) [[ -f "$icon" ]] && { run rm -f -- "$icon"; ok "removed $icon"; } ;;
      *) warn "not removing unexpected icon path $icon" ;;
    esac
  done
  if [[ -n "${DESKTOP_SHORTCUT:-}" && -f "$DESKTOP_SHORTCUT" ]]; then
    if is_ours_desktop "$DESKTOP_SHORTCUT"; then run rm -f -- "$DESKTOP_SHORTCUT"; ok "removed $DESKTOP_SHORTCUT"
    else warn "$DESKTOP_SHORTCUT wasn't made by this installer; left alone"; fi
  fi
  if [[ -n "${LOG_DIR:-}" && -d "$LOG_DIR" ]] && confirm "Delete launch logs in $LOG_DIR?" y; then
    run rm -rf -- "$LOG_DIR"
  fi
  if [[ -d "$XDG_CACHE_HOME/$APP" ]] && confirm "Delete build cache $XDG_CACHE_HOME/$APP (Wine source, several GB to re-download)?" n; then
    run rm -rf -- "$XDG_CACHE_HOME/$APP"
  fi
  step "Wine prefix"
  if [[ -n "${WINEPREFIX_DIR:-}" && -d "$WINEPREFIX_DIR" ]]; then
    info "$WINEPREFIX_DIR holds RuneLite, RuneMod, your RuneLite profiles and login."
    local purge=$OPT_PURGE_PREFIX
    if (( ! purge )) && (( ! ASSUME_YES )) && confirm "Delete the prefix too?" n; then purge=1; fi
    if (( purge )); then
      [[ -d "$WINEPREFIX_DIR/drive_c" && "$WINEPREFIX_DIR" != "$HOME" ]] \
        || die "$WINEPREFIX_DIR doesn't look like a Wine prefix; not deleting it"
      run rm -rf -- "$WINEPREFIX_DIR"; ok "removed $WINEPREFIX_DIR"
    else
      info "kept"
    fi
  fi
  run rm -f -- "$CONFIG_FILE"
  run rmdir --ignore-fail-on-non-empty "$(dirname "$CONFIG_FILE")" 2>/dev/null || true
  ok "uninstalled. Your original Proton ($PROTON_BASE) was never changed."
}

main() {
  parse_args "$@"
  case "$MODE" in
    install) do_install ;;
    rebuild) do_rebuild ;;
    uninstall) do_uninstall ;;
  esac
}

main "$@"
