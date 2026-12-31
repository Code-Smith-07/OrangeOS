#!/bin/sh
# Build the Arm64 disk image (docs/design/015, stage A2): the same GPT and
# CitrusFS layout as scripts/mkdisk.sh, with the programs from
# zig-out/arm64/bin. scripts/run-arm.sh loads it into the virtual
# machine's memory, where the kernel finds it as its first disk.
#
#   zig build arm && scripts/mkdisk-arm.sh
#   ORANGE_WPE_PROBES=1 ...    with the browser, after 'zig build arm
#                              -Dwpe-probes' (docs/design/015, stage A5)
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BIN=zig-out/arm64/bin
ROOTFS=build/arm64-rootfs
FSIMG=build/arm64-citrus.img
DISK=build/arm64-disk.img
FS_MIB=64
DISK_MIB=80
if [ "${ORANGE_WPE_PROBES:-0}" = 1 ]; then
    FS_MIB=$((FS_MIB + 900))
    DISK_MIB=$((DISK_MIB + 900))
fi

[ -f "$BIN/init" ] || { echo "mkdisk-arm: $BIN/init not found; run 'zig build arm' first" >&2; exit 1; }

rm -rf "$ROOTFS"
mkdir -p "$ROOTFS/etc" "$ROOTFS/sbin" "$ROOTFS/bin" "$ROOTFS/tmp" "$ROOTFS/data" "$ROOTFS/dev"
echo "Welcome to Orange OS." > "$ROOTFS/etc/motd"
printf 'NAME="Orange OS"\nVERSION="0.1.0"\nKERNEL="Zest"\nARCH="arm64"\n' > "$ROOTFS/etc/os-release"
cp "$BIN/init" "$ROOTFS/sbin/init"
for prog in "$BIN"/*; do
    name="$(basename "$prog")"
    case "$name" in
    # init has its own place; the browser and its helpers are large and go
    # on only when asked for (scripts/stage-wpe.sh, below).
    init | glib-probe | wpe-libs-probe | jsc | jsc-probe | https-probe | gst-probe | input-probe | wpe-render | orange-browser | WPEWebProcess | WPENetworkProcess) ;;
    *) cp "$prog" "$ROOTFS/bin/$name" ;;
    esac
done

mkdir -p "$ROOTFS/share/wallpapers" "$ROOTFS/share/pictures" "$ROOTFS/share/licenses" "$ROOTFS/Trash"
cp assets/fonts/OFL-Inter.txt "$ROOTFS/share/licenses/OFL-Inter.txt"
cp assets/fonts/OFL-JetBrainsMono.txt "$ROOTFS/share/licenses/OFL-JetBrainsMono.txt"
ZIG_LIB="$(zig env | python3 -c 'import json, sys; print(json.load(sys.stdin)["lib_dir"])')"
cp "$ZIG_LIB/libc/musl/COPYRIGHT" "$ROOTFS/share/licenses/musl-COPYRIGHT.txt"
cp userland/servers/peel/assets/coastal-glass-1280.bmp "$ROOTFS/share/wallpapers/coastal-glass.bmp"
cp userland/servers/peel/assets/citrus-atelier-1280.bmp "$ROOTFS/share/wallpapers/citrus-atelier.bmp"
cp userland/servers/peel/assets/midnight-aurora-1280.bmp "$ROOTFS/share/wallpapers/midnight-aurora.bmp"
cp assets/pictures/*.png "$ROOTFS/share/pictures/"
printf '127.0.0.1\tlocalhost\n' > "$ROOTFS/etc/hosts"
printf 'nameserver 10.0.2.3\n' > "$ROOTFS/etc/resolv.conf"
# TLS trust store, as on the PC disk (scripts/mkdisk.sh).
if [ -f build/wpe/sources/cacert-2026-09-25.pem ]; then
    mkdir -p "$ROOTFS/etc/ssl"
    cp build/wpe/sources/cacert-2026-09-25.pem "$ROOTFS/etc/ssl/cert.pem"
fi

# The desktop, as on the PC (scripts/mkdisk.sh); the shell also runs on the
# serial console. ORANGE_ARM_DESKTOP=0 starts only the shell.
if [ "${ORANGE_ARM_DESKTOP:-1}" = 1 ] && [ -f "$BIN/peel" ]; then
cat > "$ROOTFS/etc/seed.conf" <<'CONF'
# Orange OS service configuration (Arm64)
# <name> <path> <policy>   policy: once | respawn | essential
peel    /bin/peel    essential
host-agent /bin/host-agent once
host-probe /bin/host-probe once
greetd  /bin/greetd  respawn
squeeze /bin/squeeze once
grove   /bin/grove   once
juice   /bin/juice   essential
CONF
# The sound check (tools/audio_smoke.py), as on the PC.
if [ "${ORANGE_AUDIO_PROBE:-0}" = 1 ]; then
    printf 'audio-probe /bin/audio-probe once\n' >> "$ROOTFS/etc/seed.conf"
fi
else
cat > "$ROOTFS/etc/seed.conf" <<'CONF'
# Orange OS service configuration (Arm64, shell only)
# <name> <path> <policy>   policy: once | respawn | essential
juice   /bin/juice   essential
CONF
fi

if [ "${ORANGE_WPE_PROBES:-0}" = 1 ]; then
    sh scripts/stage-wpe.sh "$BIN" "$ROOTFS" build/wpe-arm64
    if [ "${ORANGE_INPUT_PROBE:-0}" = 1 ]; then
        printf 'input-probe /bin/input-probe once\n' >> "$ROOTFS/etc/seed.conf"
    fi
    if [ "${ORANGE_MEDIA_PROBE:-0}" = 1 ]; then
        printf 'gst-probe /bin/gst-probe once\n' >> "$ROOTFS/etc/seed.conf"
    fi
fi

# Programs built with their symbols (-Dwpe-symbols) are larger: grow to fit.
NEEDED=$(($(du -sm "$ROOTFS" | cut -f1) * 11 / 10 + 32))
if [ "$NEEDED" -gt "$FS_MIB" ]; then
    DISK_MIB=$((DISK_MIB + NEEDED - FS_MIB))
    FS_MIB=$NEEDED
fi
python3 tools/mkcitrusfs/mkcitrusfs.py "$FSIMG" "$ROOTFS" "$FS_MIB"
python3 tools/mkdisk/mkdisk.py "$DISK" "$DISK_MIB" "$FSIMG"
# The data disk (/data: Documents, settings, the browser's cookies). Kept
# when it exists, so rebuilding the system never erases what is saved.
python3 tools/mkdata.py build/arm64-data.img --keep
echo "mkdisk-arm: $DISK ready ($(ls "$ROOTFS/bin" | wc -l | tr -d ' ') programs)"
