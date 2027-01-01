#!/bin/sh
# Put the browser (Orange Browser, WebKit's helper processes, their data and
# licences) into a root filesystem being built. Shared by scripts/mkdisk.sh
# (PC) and scripts/mkdisk-arm.sh (Arm64):
#
#   stage-wpe.sh <programs> <root filesystem> <tools/wpe build tree>
set -eu
cd "$(dirname "$0")/.."
BIN="$1"
ROOTFS="$2"
WPE="$3"

for prog in glib-probe wpe-libs-probe jsc jsc-probe https-probe gst-probe input-probe wpe-render orange-browser; do
    if [ ! -f "$BIN/$prog" ]; then
        echo "stage-wpe: ERROR - $BIN/$prog not found; build with -Dwpe-probes first" >&2
        exit 1
    fi
    cp "$BIN/$prog" "$ROOTFS/bin/$prog"
done
# fontconfig's configuration and other data installed by the trial
# libraries (tools/wpe/build_deps.py), and the fonts it should find.
cp -R "$WPE/rootfs/." "$ROOTFS/"
mkdir -p "$ROOTFS/share/wpe-tests"
cp userland/bin/jsc-probe/probe.js "$ROOTFS/share/wpe-tests/jsc-probe.js"
cp userland/bin/jsc-probe/jit.js "$ROOTFS/share/wpe-tests/jsc-jit.js"
cp -R userland/share/wpe-tests/media "$ROOTFS/share/wpe-tests/"
cp userland/bin/wpe-render/hello.html "$ROOTFS/share/wpe-tests/hello.html"
# Orange Browser's own pages.
mkdir -p "$ROOTFS/share/browser"
cp userland/share/browser/*.html userland/share/browser/*.css "$ROOTFS/share/browser/"
cp userland/share/browser/browser.png "$ROOTFS/share/browser/"
if [ "${ORANGE_BROWSER_AUTOSTART:-0}" = 1 ]; then
    printf 'browser /bin/orange-browser once\n' >> "$ROOTFS/etc/seed.conf"
fi
# Debug images: web page console messages go to the serial log.
if [ "${ORANGE_BROWSER_CONSOLE:-0}" = 1 ]; then
    mkdir -p "$ROOTFS/etc/orange-browser"
    : > "$ROOTFS/etc/orange-browser/console"
    # F12 in the browser runs this in the page (ORANGE_BROWSER_INSPECT=file).
    if [ -n "${ORANGE_BROWSER_INSPECT:-}" ] && [ -f "$ORANGE_BROWSER_INSPECT" ]; then
        cp "$ORANGE_BROWSER_INSPECT" "$ROOTFS/etc/orange-browser/inspect.js"
    fi
    # Runs in every page before its own scripts (ORANGE_BROWSER_START=file).
    if [ -n "${ORANGE_BROWSER_START:-}" ] && [ -f "$ORANGE_BROWSER_START" ]; then
        cp "$ORANGE_BROWSER_START" "$ROOTFS/etc/orange-browser/start.js"
    fi
fi
# Content types by file name, for file:// URLs (GIO's xdgmime).
mkdir -p "$ROOTFS/usr/share/mime"
cp userland/share/mime/globs2 "$ROOTFS/usr/share/mime/globs2"
# WebKit starts its helper processes from the libexec directory compiled
# into it (GNUInstallDirs makes it /usr/libexec for the prefix /).
mkdir -p "$ROOTFS/usr/libexec/wpe-webkit-2.0"
for prog in WPEWebProcess WPENetworkProcess; do
    cp "$BIN/$prog" "$ROOTFS/usr/libexec/wpe-webkit-2.0/$prog"
done
tools/wpe/test_certs.sh
cp build/wpe/test-certs/ca.pem "$ROOTFS/share/wpe-tests/test-ca.pem"
# The HTTPS fixture's certificate, which the browser trusts for
# 10.0.2.2 only in these test images (tools/browser_smoke.py).
cp build/wpe/test-certs/server.pem "$ROOTFS/share/wpe-tests/allow-tls.pem"
# OrangeOS's default fonts for the generic families (B10).
cp userland/share/fontconfig/56-orangeos-defaults.conf "$ROOTFS/etc/fonts/conf.d/"
mkdir -p "$ROOTFS/share/fonts"
cp assets/fonts/Inter.ttf assets/fonts/JetBrainsMono.ttf "$ROOTFS/share/fonts/"
# Each library's licence travels with the binaries linking it.
for src in "$WPE"/src/*/; do
    name=$(basename "$src")
    case "$name" in bison-*) continue ;; esac # a build tool, not shipped
    for notice in "$src"COPYING* "$src"LICENSE* "$src"LICENCE* "$src"COPYRIGHT* "$src"NOTICE*; do
        if [ -f "$notice" ]; then cp "$notice" "$ROOTFS/share/licenses/$name-$(basename "$notice")"; fi
    done
done
