#!/bin/bash
# Runs inside the Proton steamrt4 SDK container. Builds only winex11 (x86_64 + i386 unix .so).
set -euxo pipefail
cd /work
if [ ! -f src/configure ]; then rm -rf src && cp -a wine src && cd src
rm -rf .git
autoreconf -fi
tools/make_requests
python3 dlls/winevulkan/make_vulkan -x vk.xml -X video.xml || python3 dlls/winevulkan/make_vulkan
tools/make_specfiles || true
fi
# refresh patched sources
cp -a wine/dlls/winex11.drv/. /work/src/dlls/winex11.drv/
cd /work
mkdir -p build64 && cd build64
[ -f Makefile ] || ../src/configure --enable-win64 --enable-archs=x86_64,i386 --disable-tests --with-mingw=gcc CFLAGS="-O2 -g -Wno-discarded-qualifiers" > configure.log 2>&1 || { tail -50 configure.log; exit 1; }
grep -E "XComposite|Xrandr|Xinput|vulkan|Xinerama|Xcursor|XFixes" config.log | grep -E "result|checking for -l" | tail -30 || true
make -j"$(nproc)" __tooldeps__ >/dev/null
make -j"$(nproc)" include >/dev/null 2>&1 || true
make -j"$(nproc)" dlls/winex11.drv/winex11.so 2>&1 | tail -30
ls -la dlls/winex11.drv/*.so
