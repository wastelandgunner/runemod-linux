#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 the RuneMod-on-Linux contributors
# build-winex11.sh: build RuneMod's patched winex11.so for a given Proton install.
#
# Maps the Proton build to the exact ValveSoftware/wine commit it ships, fetches that commit
# (shallow), applies the RuneMod onscreen-child patch, builds ONLY dlls/winex11.drv/winex11.so
# in Proton's own steamrt4 SDK container, checks it against the stock winex11.so of that Proton,
# and writes:
#     <out>/winex11.so      (strip --strip-debug'd, goes to files/lib/wine/x86_64-unix/)
#     <out>/manifest.json   (proton version, wine commit, sha256s, verification results)
#     <out>/build.log       (full container build log)
#
# It never touches the Proton install it reads, never touches RuneLite/RuneMod, never launches
# anything. Only Wine's X11 display driver is rebuilt.
#
# Usage:
#   build-winex11.sh --proton DIR --out DIR [options]
#
# Options:
#   --proton DIR        Proton install to build for (folder holding "proton" and "version").
#   --out DIR           Output folder (created; must be empty or not exist).
#   --engine NAME       podman | docker (default: podman if installed, else docker).
#                       "host" builds without a container: TESTING ONLY, output is marked
#                       unsupported and must not be installed.
#   --patch FILE        Patch to apply (default: ../patches/T5-onscreen-child.patch next to
#                       this script's folder, else ./T5-onscreen-child.patch).
#   --proton-tag TAG    Skip reading the version file's build name; use this Proton git tag.
#   --wine-commit SHA   Skip the Proton tag lookup; build this ValveSoftware/wine commit.
#   --sdk-image IMAGE   Build image (default: the steamrt4 SDK tag the fix was built with).
#   --work DIR          Cache for sources/builds (default: ~/.cache/runemod-linux/build).
#   --jobs N            Parallel make jobs (default: nproc).
#   --check-only        Map + fetch + test that the patch applies, then stop (no build).
#   -h, --help          This help.
#
# Exit codes:
#   0 ok, 2 usage, 3 missing dependency or container engine, 4 cannot map Proton to a wine
#   commit, 5 fetch failed, 6 patch does not apply, 7 build failed, 8 output verification failed.
#
# License: LGPL-2.1-or-later (same as Wine). The patch and this script are the
# "corresponding source" for any winex11.so built with them.

set -euo pipefail
shopt -s nullglob
# sort/comm must agree on collation between the container and the host
export LC_ALL=C

SCRIPT_VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

PROTON_REPO="https://github.com/ValveSoftware/Proton.git"
WINE_REPO="https://github.com/ValveSoftware/wine.git"
DEFAULT_SDK_IMAGE="registry.gitlab.steamos.cloud/proton/steamrt4/sdk/x86_64:4.0.20260714.251823-0"
# The build the patch was written and verified against. Used in error messages only.
KNOWN_GOOD_TAG="experimental-11.0-20261123b"
KNOWN_GOOD_WINE="4c5e47d409a8012da3c678f09650acef4a7a27a1"
# Symbols the patch is known to newly import from libX11 / libXext. Anything else new is
# reported as a warning (not an error) in the manifest.
EXPECTED_NEW_IMPORTS="XRaiseWindow XMapRaised XShapeCombineMask XShapeCombineRectangles"
CONFIGURE_FLAGS='--enable-win64 --enable-archs=x86_64,i386 --disable-tests --with-mingw=gcc'
CONFIGURE_CFLAGS='-O2 -g -Wno-discarded-qualifiers'

PROTON_DIR="" OUT_DIR="" ENGINE="" PATCH="" PROTON_TAG="" WINE_COMMIT=""
SDK_IMAGE="$DEFAULT_SDK_IMAGE" WORK="${XDG_CACHE_HOME:-$HOME/.cache}/runemod-linux/build"
JOBS="" CHECK_ONLY=0

# ---------------------------------------------------------------------------------------------
say()  { printf '[build-winex11] %s\n' "$*" >&2; }
warn() { printf '[build-winex11] WARNING: %s\n' "$*" >&2; }
die()  { local code="$1"; shift; printf '[build-winex11] ERROR: %s\n' "$*" >&2; exit "$code"; }
usage() { sed -n '/^# build-winex11.sh:/,/^# License/p' "$0" | sed -e 's/^# \{0,1\}//' -e '/^License/d'; }

need() { command -v "$1" >/dev/null 2>&1 || die 3 "'$1' is required but not installed. $2"; }

json_str() {  # escape a string for JSON
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/}"; s="${s//$'\t'/\\t}"
  printf '"%s"' "$s"
}
json_list() {  # space/newline separated words -> JSON array of strings
  local first=1 w
  printf '['
  for w in $1; do
    [ $first -eq 1 ] || printf ', '
    json_str "$w"; first=0
  done
  printf ']'
}

# retry CMD...: network commands get 4 attempts with backoff
retry() {
  local n=0 delay=2
  until "$@"; do
    n=$((n + 1))
    [ $n -ge 4 ] && return 1
    warn "network command failed, retrying in ${delay}s: $*"
    sleep "$delay"; delay=$((delay * 2))
  done
}

# ---------------------------------------------------------------------------------------------
while [ $# -gt 0 ]; do
  case "$1" in
    --proton)      PROTON_DIR="${2:-}"; shift 2 ;;
    --out)         OUT_DIR="${2:-}"; shift 2 ;;
    --engine)      ENGINE="${2:-}"; shift 2 ;;
    --patch)       PATCH="${2:-}"; shift 2 ;;
    --proton-tag)  PROTON_TAG="${2:-}"; shift 2 ;;
    --wine-commit) WINE_COMMIT="${2:-}"; shift 2 ;;
    --sdk-image)   SDK_IMAGE="${2:-}"; shift 2 ;;
    --work)        WORK="${2:-}"; shift 2 ;;
    --jobs)        JOBS="${2:-}"; shift 2 ;;
    --check-only)  CHECK_ONLY=1; shift ;;
    -h|--help)     usage; exit 0 ;;
    *) usage >&2; die 2 "unknown argument: $1" ;;
  esac
done

[ -n "$PROTON_DIR" ] || { usage >&2; die 2 "--proton is required"; }
[ "$CHECK_ONLY" -eq 1 ] || [ -n "$OUT_DIR" ] || { usage >&2; die 2 "--out is required"; }
[ -z "$JOBS" ] || [[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die 2 "--jobs must be a positive number"
[ -z "$WINE_COMMIT" ] || [[ "$WINE_COMMIT" =~ ^[0-9a-f]{40}$ ]] || die 2 "--wine-commit must be a full 40-character commit id"

need git "Install git with your package manager (e.g. sudo pacman -S git)."
need sha256sum "It is part of coreutils."
need tar ""

# Patch
if [ -z "$PATCH" ]; then
  for p in "$SCRIPT_DIR/../patches/T5-onscreen-child.patch" "$SCRIPT_DIR/T5-onscreen-child.patch"; do
    [ -f "$p" ] && { PATCH="$p"; break; }
  done
fi
[ -n "$PATCH" ] && [ -f "$PATCH" ] || die 2 "patch file not found (use --patch FILE)"
PATCH="$(cd "$(dirname "$PATCH")" && pwd)/$(basename "$PATCH")"
PATCH_SHA="$(sha256sum "$PATCH" | cut -d' ' -f1)"

# Proton install + stock winex11.so
[ -d "$PROTON_DIR" ] || die 2 "Proton folder not found: $PROTON_DIR"
PROTON_DIR="$(cd "$PROTON_DIR" && pwd)"
[ -f "$PROTON_DIR/version" ] && [ -e "$PROTON_DIR/proton" ] ||
  die 2 "$PROTON_DIR does not look like a Proton install (expected files 'proton' and 'version')."
PROTON_VERSION="$(tr -d '\r' < "$PROTON_DIR/version" | sed -e 's/[[:space:]]*$//')"
STOCK_REL=""
for rel in files/lib/wine/x86_64-unix/winex11.so files/lib64/wine/x86_64-unix/winex11.so; do
  [ -f "$PROTON_DIR/$rel" ] && { STOCK_REL="$rel"; break; }
done
[ -n "$STOCK_REL" ] || die 2 "no x86_64-unix/winex11.so in $PROTON_DIR/files. Is this a 64-bit Proton 9 or newer?"
STOCK_SO="$PROTON_DIR/$STOCK_REL"
STOCK_SHA="$(sha256sum "$STOCK_SO" | cut -d' ' -f1)"
say "Proton: $PROTON_DIR"
say "  version file: $PROTON_VERSION"

# Output folder
if [ "$CHECK_ONLY" -eq 0 ]; then
  if [ -e "$OUT_DIR" ]; then
    [ -d "$OUT_DIR" ] || die 2 "--out exists and is not a folder: $OUT_DIR"
    [ -z "$(ls -A "$OUT_DIR")" ] || die 2 "--out folder is not empty: $OUT_DIR"
  fi
  mkdir -p "$OUT_DIR"
  OUT_DIR="$(cd "$OUT_DIR" && pwd)"
fi

# Engine
if [ "$CHECK_ONLY" -eq 0 ]; then
  if [ -z "$ENGINE" ]; then
    if command -v podman >/dev/null 2>&1; then ENGINE=podman
    elif command -v docker >/dev/null 2>&1; then ENGINE=docker
    else die 3 "no container engine found. Install podman (recommended: sudo pacman -S podman) or docker."
    fi
  fi
  case "$ENGINE" in
    podman|docker) need "$ENGINE" "" ;;
    host) warn "--engine host: building with this machine's toolchain. TESTING ONLY; the result is marked unsupported." ;;
    *) die 2 "--engine must be podman, docker or host" ;;
  esac
fi

mkdir -p "$WORK"
WORK="$(cd "$WORK" && pwd)"

# ---------------------------------------------------------------------------------------------
# 1. Proton build -> Proton git tag -> wine submodule commit
if [ -z "$WINE_COMMIT" ]; then
  if [ -z "$PROTON_TAG" ]; then
    # version file is "<unix timestamp> <build name>", e.g. "1763900000 experimental-11.0-20261123b"
    PROTON_TAG="$(awk '{print $NF}' <<<"$PROTON_VERSION")"
    # build names carry an arch suffix the git tags don't have (e.g. experimental-11.0-20261123b-x86_64)
    PROTON_TAG="${PROTON_TAG%-x86_64}"; PROTON_TAG="${PROTON_TAG%-arm64}"; PROTON_TAG="${PROTON_TAG%-aarch64}"
  fi
  [ -n "$PROTON_TAG" ] || die 4 "could not read a build name from $PROTON_DIR/version"
  map_cache="$WORK/proton-map/$PROTON_TAG"
  if [ -s "$map_cache" ]; then
    WINE_COMMIT="$(cat "$map_cache")"
  else
    say "Looking up Proton tag '$PROTON_TAG' in $PROTON_REPO"
    tagref="$(retry git ls-remote --tags "$PROTON_REPO" "refs/tags/$PROTON_TAG")" ||
      die 5 "could not reach $PROTON_REPO (network?)"
    [ -n "$tagref" ] || die 4 "Proton build '$PROTON_TAG' has no matching tag in ValveSoftware/Proton.
  This happens with bleeding-edge or custom Proton builds. Fix: pick a released Proton
  Experimental build, or pass --wine-commit <sha> if you know the wine commit it was built from.
  The patch was made for $KNOWN_GOOD_TAG (wine $KNOWN_GOOD_WINE)."
    tmp="$(mktemp -d "$WORK/proton-tag.XXXXXX")"
    git -C "$tmp" init -q
    retry git -C "$tmp" fetch -q --depth=1 --filter=tree:0 "$PROTON_REPO" "refs/tags/$PROTON_TAG" ||
      { rm -rf "$tmp"; die 5 "could not fetch Proton tag $PROTON_TAG"; }
    WINE_COMMIT="$(git -C "$tmp" ls-tree FETCH_HEAD wine | awk '$2=="commit"{print $3}')"
    rm -rf "$tmp"
    [[ "$WINE_COMMIT" =~ ^[0-9a-f]{40}$ ]] || die 4 "Proton tag $PROTON_TAG has no 'wine' submodule entry."
    mkdir -p "$WORK/proton-map"; printf '%s\n' "$WINE_COMMIT" > "$map_cache"
  fi
else
  if [ -z "$PROTON_TAG" ]; then
    PROTON_TAG="$(awk '{print $NF}' <<<"$PROTON_VERSION")"
    PROTON_TAG="${PROTON_TAG%-x86_64}"; PROTON_TAG="${PROTON_TAG%-arm64}"; PROTON_TAG="${PROTON_TAG%-aarch64}"
  fi
fi
say "  proton tag:   $PROTON_TAG"
say "  wine commit:  $WINE_COMMIT"

# 2. Fetch wine at that commit (shallow, cached)
CDIR="$WORK/wine-$WINE_COMMIT"
PRISTINE="$CDIR/pristine"
if ! git -C "$PRISTINE" rev-parse -q --verify "$WINE_COMMIT^{commit}" >/dev/null 2>&1; then
  say "Fetching ValveSoftware/wine $WINE_COMMIT (shallow, about 300 MB)"
  rm -rf "$PRISTINE"; mkdir -p "$PRISTINE"
  git -C "$PRISTINE" init -q
  retry git -C "$PRISTINE" fetch -q --depth=1 "$WINE_REPO" "$WINE_COMMIT" ||
    { rm -rf "$PRISTINE"; die 5 "could not fetch wine commit $WINE_COMMIT from $WINE_REPO"; }
fi
git -C "$PRISTINE" -c advice.detachedHead=false checkout -q -f "$WINE_COMMIT"
git -C "$PRISTINE" clean -fdxq

# 3. Does the patch apply?
if ! apply_err="$(git -C "$PRISTINE" apply --check "$PATCH" 2>&1)"; then
  die 6 "the RuneMod winex11 patch does not apply to this Proton.
  Proton:      $PROTON_VERSION
  wine commit: $WINE_COMMIT
  patch:       $(basename "$PATCH") (made for $KNOWN_GOOD_TAG, wine ${KNOWN_GOOD_WINE:0:7})

  Valve changed Wine's X11 driver since the patch was written, so it has to be updated before
  it can be used with this Proton. Nothing was built and nothing was installed. Options:
    - Keep using a patched copy you built earlier. Copies in compatibilitytools.d are not
      changed by Steam updates, so a copy that worked keeps working.
    - Check the project for an updated patch, then re-run with --patch FILE.
    - Advanced: --proton-tag $KNOWN_GOOD_TAG builds the known-good wine, but its winex11.so
      will fail the check against this Proton's files on purpose (mismatched driver).

  git apply said:
$(printf '%s\n' "$apply_err" | sed 's/^/    /')"
fi
PATCHED_FILES="$(git -C "$PRISTINE" apply --numstat "$PATCH" | awk '{print $3}')"
say "Patch applies cleanly ($(wc -w <<<"$PATCHED_FILES") files)."
if [ "$CHECK_ONLY" -eq 1 ]; then
  say "--check-only: stopping before the build."
  exit 0
fi

# 4. Prepare the generated source tree (cached per commit) and drop the patched files in
SRC="$CDIR/src"
if [ ! -f "$SRC/.rm-generated" ] && [ -d "$SRC" ]; then rm -rf "$SRC"; fi
if [ ! -d "$SRC" ]; then
  say "Creating build source tree"
  mkdir -p "$SRC"
  git -C "$PRISTINE" archive HEAD | tar -x -C "$SRC"
fi
# put back pristine copies of whatever an earlier run patched (fresh mtime so make rebuilds)
if [ -f "$CDIR/.patched-files" ]; then
  while read -r f; do
    [ -n "$f" ] || continue
    if git -C "$PRISTINE" cat-file -e "HEAD:$f" 2>/dev/null; then
      git -C "$PRISTINE" show "HEAD:$f" > "$SRC/$f"
    else rm -f "$SRC/$f"; fi
  done < "$CDIR/.patched-files"
fi
git -C "$PRISTINE" apply "$PATCH"
for f in $PATCHED_FILES; do
  mkdir -p "$SRC/$(dirname "$f")"
  if [ -f "$PRISTINE/$f" ]; then cat "$PRISTINE/$f" > "$SRC/$f.rm-tmp" && mv -f "$SRC/$f.rm-tmp" "$SRC/$f"; touch "$SRC/$f"
  else rm -f "$SRC/$f"; fi
done
printf '%s\n' "$PATCHED_FILES" > "$CDIR/.patched-files"
git -C "$PRISTINE" checkout -q -f "$WINE_COMMIT"; git -C "$PRISTINE" clean -fdxq

# 5. Build (in the container)
img_key="$(printf '%s|%s|%s' "$SDK_IMAGE" "$CONFIGURE_FLAGS" "$CONFIGURE_CFLAGS" | sha256sum | cut -c1-12)"
[ "$ENGINE" = host ] && img_key="host-$img_key"
BUILD_REL="build64-$img_key"
STAGE="$CDIR/stage"; rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -f "$STOCK_SO" "$STAGE/stock-winex11.so"

cat > "$CDIR/inner-build.sh" <<'INNER'
#!/bin/bash
# Runs inside the steamrt4 SDK container (or on the host with --engine host).
# W = cache folder for this wine commit; B = build folder name; J = make jobs.
set -euo pipefail
export LC_ALL=C
cd "$W/src"
if [ ! -f .rm-generated ]; then
  echo "== generating sources (autoreconf, make_requests, make_vulkan, make_specfiles)"
  autoreconf -fi
  tools/make_requests
  python3 dlls/winevulkan/make_vulkan -x vk.xml -X video.xml || python3 dlls/winevulkan/make_vulkan
  tools/make_specfiles || true
  touch .rm-generated
fi
mkdir -p "$W/$B" && cd "$W/$B"
if [ ! -f Makefile ]; then
  echo "== configure $CONFIGURE_FLAGS"
  # shellcheck disable=SC2086
  if ! ../src/configure $CONFIGURE_FLAGS CFLAGS="$CONFIGURE_CFLAGS" > configure.log 2>&1; then
    tail -50 configure.log; rm -f Makefile; exit 1
  fi
fi
grep -E "XComposite|Xrandr|Xinput|vulkan|Xinerama|Xcursor|XFixes|XShape" config.log | grep -E "result|checking for -l" | tail -30 || true
echo "== make tools + headers"
make -j"$J" __tooldeps__ >/dev/null
make -j"$J" include >/dev/null 2>&1 || true
echo "== make dlls/winex11.drv/winex11.so"
rm -f dlls/winex11.drv/winex11.so
make -j"$J" dlls/winex11.drv/winex11.so
cp -f dlls/winex11.drv/winex11.so "$W/stage/winex11.so"
strip --strip-debug "$W/stage/winex11.so"
# facts for verification, for both the new and the stock .so
for n in winex11 stock-winex11; do
  f="$W/stage/$n.so"
  readelf -h "$f" | awk -F: '/Class:|Machine:/{gsub(/^ +/,"",$2); print $2}' > "$W/stage/$n.elf"
  readelf -d "$f" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | sort -u > "$W/stage/$n.needed"
  nm -D --defined-only "$f" | awk '$2 ~ /[TDBRVW]/{print $3}' | sort -u > "$W/stage/$n.exports"
  nm -D --undefined-only "$f" | awk '{print $NF}' | sed 's/@.*//' | sort -u > "$W/stage/$n.imports"
  { readelf -V "$f" | grep -o 'GLIBC_[0-9][0-9.]*' || true; } | sort -u -V | tail -1 > "$W/stage/$n.glibc"
done
echo "== done"
INNER
chmod +x "$CDIR/inner-build.sh"

J="${JOBS:-$(nproc 2>/dev/null || echo 4)}"
LOG="$OUT_DIR/build.log"
say "Building winex11.so with $ENGINE$([ "$ENGINE" = host ] || echo " ($SDK_IMAGE)"). First build takes 10 to 30 minutes; log: $LOG"
case "$ENGINE" in
  podman|docker)
    if ! "$ENGINE" image exists "$SDK_IMAGE" >/dev/null 2>&1 && ! "$ENGINE" image inspect "$SDK_IMAGE" >/dev/null 2>&1; then
      say "Downloading the Proton SDK image (several GB, one time)"
      retry "$ENGINE" pull "$SDK_IMAGE" || die 5 "could not download $SDK_IMAGE"
    fi
    run_opts=(--rm -v "$CDIR:/rmwork:Z" -e W=/rmwork -e B="$BUILD_REL" -e J="$J"
              -e CONFIGURE_FLAGS="$CONFIGURE_FLAGS" -e CONFIGURE_CFLAGS="$CONFIGURE_CFLAGS" -e HOME=/tmp)
    # rootless podman maps root to you; with docker, run as you so the cache stays yours
    [ "$ENGINE" = docker ] && run_opts+=(--user "$(id -u):$(id -g)")
    build_cmd=("$ENGINE" run "${run_opts[@]}" "$SDK_IMAGE" bash /rmwork/inner-build.sh)
    ;;
  host)
    build_cmd=(env W="$CDIR" B="$BUILD_REL" J="$J" CONFIGURE_FLAGS="$CONFIGURE_FLAGS"
               CONFIGURE_CFLAGS="$CONFIGURE_CFLAGS" bash "$CDIR/inner-build.sh")
    ;;
esac
if ! "${build_cmd[@]}" > "$LOG" 2>&1; then
  printf '\n--- last 40 lines of %s ---\n' "$LOG" >&2; tail -40 "$LOG" >&2
  die 7 "the winex11 build failed (full log: $LOG). Nothing was installed."
fi
[ -s "$STAGE/winex11.so" ] || die 7 "build finished but produced no winex11.so (log: $LOG)"

# 6. Verify against stock
fail=""
[ "$(cat "$STAGE/winex11.elf")" = "$(cat "$STAGE/stock-winex11.elf")" ] ||
  fail+="ELF class/machine differs from stock. "
needed_match=true exports_match=true glibc_ok=true
if ! cmp -s "$STAGE/winex11.needed" "$STAGE/stock-winex11.needed"; then
  needed_match=false
  fail+="linked libraries differ from stock: $( { diff "$STAGE/stock-winex11.needed" "$STAGE/winex11.needed" || true; } | grep '^[<>]' | tr '\n' ' ' || true). "
fi
if ! cmp -s "$STAGE/winex11.exports" "$STAGE/stock-winex11.exports"; then
  exports_match=false
  fail+="exported symbols differ from stock: $( { diff "$STAGE/stock-winex11.exports" "$STAGE/winex11.exports" || true; } | grep '^[<>]' | head -10 | tr '\n' ' ' || true). "
fi
new_imports="$(comm -13 "$STAGE/stock-winex11.imports" "$STAGE/winex11.imports" | tr '\n' ' ')"
dropped_imports="$(comm -23 "$STAGE/stock-winex11.imports" "$STAGE/winex11.imports" | tr '\n' ' ')"
unexpected=""
for s in $new_imports; do
  case " $EXPECTED_NEW_IMPORTS " in *" $s "*) ;; *) unexpected+="$s " ;; esac
done
[ -z "$unexpected" ] || warn "$(wc -w <<<"$unexpected") new imported symbols not seen before, e.g. $(tr ' ' '\n' <<<"$unexpected" | head -8 | tr '\n' ' ')(full list in manifest.json)"
g_new="$(cat "$STAGE/winex11.glibc")" g_stock="$(cat "$STAGE/stock-winex11.glibc")"
if [ -n "$g_new" ] && [ -n "$g_stock" ] && [ "$(printf '%s\n%s\n' "$g_stock" "$g_new" | sort -V | tail -1)" != "$g_stock" ]; then
  glibc_ok=false; fail+="needs $g_new but stock only needs $g_stock (wrong build image?). "
fi
if [ "$ENGINE" = host ]; then
  warn "host build: skipping the hard verification gate, output is for testing only."
elif [ -n "$fail" ]; then
  die 8 "the built winex11.so does not match this Proton's stock driver: $fail
  It was NOT copied to $OUT_DIR. Full log: $LOG"
fi

# 7. Output
cp -f "$STAGE/winex11.so" "$OUT_DIR/winex11.so"
SO_SHA="$(sha256sum "$OUT_DIR/winex11.so" | cut -d' ' -f1)"
SO_SIZE="$(stat -c %s "$OUT_DIR/winex11.so")"
supported=true; [ "$ENGINE" = host ] && supported=false
{
  printf '{\n'
  printf '  "schema": 1,\n'
  printf '  "builder": %s,\n' "$(json_str "build-winex11.sh $SCRIPT_VERSION")"
  printf '  "supported": %s,\n' "$supported"
  printf '  "proton_version": %s,\n' "$(json_str "$PROTON_VERSION")"
  printf '  "proton_tag": %s,\n' "$(json_str "$PROTON_TAG")"
  printf '  "proton_dir": %s,\n' "$(json_str "$PROTON_DIR")"
  printf '  "wine_repo": %s,\n' "$(json_str "$WINE_REPO")"
  printf '  "wine_commit": %s,\n' "$(json_str "$WINE_COMMIT")"
  printf '  "patch_file": %s,\n' "$(json_str "$(basename "$PATCH")")"
  printf '  "patch_sha256": %s,\n' "$(json_str "$PATCH_SHA")"
  printf '  "patched_files": %s,\n' "$(json_list "$PATCHED_FILES")"
  printf '  "install_path": %s,\n' "$(json_str "$STOCK_REL")"
  printf '  "winex11_sha256": %s,\n' "$(json_str "$SO_SHA")"
  printf '  "winex11_size": %s,\n' "$SO_SIZE"
  printf '  "stock_winex11_sha256": %s,\n' "$(json_str "$STOCK_SHA")"
  printf '  "sdk_image": %s,\n' "$(json_str "$([ "$ENGINE" = host ] && echo "none (host build, testing only)" || echo "$SDK_IMAGE")")"
  printf '  "engine": %s,\n' "$(json_str "$ENGINE")"
  printf '  "configure_flags": %s,\n' "$(json_str "$CONFIGURE_FLAGS CFLAGS=$CONFIGURE_CFLAGS")"
  printf '  "built_at": %s,\n' "$(json_str "$(date -u +%Y-%m-%dT%H:%M:%SZ)")"
  printf '  "verification": {\n'
  printf '    "needed_libs_match_stock": %s,\n' "$needed_match"
  printf '    "exports_match_stock": %s,\n' "$exports_match"
  printf '    "glibc_not_newer_than_stock": %s,\n' "$glibc_ok"
  printf '    "glibc_max": %s,\n' "$(json_str "$g_new")"
  printf '    "stock_glibc_max": %s,\n' "$(json_str "$g_stock")"
  printf '    "new_imports": %s,\n' "$(json_list "$new_imports")"
  printf '    "unexpected_new_imports": %s,\n' "$(json_list "$unexpected")"
  printf '    "dropped_imports": %s\n' "$(json_list "$dropped_imports")"
  printf '  },\n'
  printf '  "env_to_enable": "WINE_X11_ONSCREEN_CHILD=1",\n'
  printf '  "license": "LGPL-2.1-or-later"\n'
  printf '}\n'
} > "$OUT_DIR/manifest.json"

say "Done."
say "  $OUT_DIR/winex11.so  sha256 $SO_SHA"
say "  $OUT_DIR/manifest.json"
say "  install into a COPY of this Proton at: $STOCK_REL"
