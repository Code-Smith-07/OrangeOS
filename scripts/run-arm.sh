#!/bin/sh
# Boot Orange OS for Arm64 (docs/design/015) in QEMU.
#
#   scripts/run-arm.sh            native speed where the host is Arm
#   ORANGE_ARM_ACCEL=tcg ...      force emulation (any host)
#   ORANGE_ARM_DISPLAY=none ...   no window (tests)
#   ORANGE_VM_CPUS=4 ...          processors (default 4)
#   ORANGE_VM_MEMORY=3072 ...     megabytes (default 3072, as the PC machine:
#                                 the browser needs them)
#
# On an Apple Silicon Mac the processor is not emulated: Apple's Hypervisor
# runs the guest's Arm instructions directly, the way Parallels runs the Arm
# build of Windows. Extra arguments are passed to QEMU.
set -e
cd "$(dirname "$0")/.."
KERNEL=zig-out/bin/kernel-arm64.elf
DISK="${ORANGE_ARM_DISK:-build/arm64-disk.img}"
[ -f "$KERNEL" ] || { echo "run-arm: build it first: zig build arm" >&2; exit 1; }
[ -f "$DISK" ] || { echo "run-arm: make the disk first: scripts/mkdisk-arm.sh" >&2; exit 1; }
# Devices are paravirtual (virtio), as Parallels and VMware use: the disk
# image itself (writes are kept; ORANGE_ARM_SNAPSHOT=1 discards them), the
# network (QEMU's user network, like the x86 machine's), a keyboard and a
# tablet (the pointer follows the Mac's, no grabbing).
SNAPSHOT=off
[ "${ORANGE_ARM_SNAPSHOT:-0}" = 1 ] && SNAPSHOT=on
POINTER="${ORANGE_ARM_POINTER:-virtio-tablet-device}"
DATA="${ORANGE_ARM_DATA:-build/arm64-data.img}"
DATA_ARGS=""
[ -f "$DATA" ] && DATA_ARGS="-drive id=data0,file=$DATA,format=raw,if=none -device virtio-blk-device,drive=data0"

ACCEL="${ORANGE_ARM_ACCEL:-}"
if [ -z "$ACCEL" ]; then
    ACCEL=tcg
    if [ "$(uname -m)" = arm64 ] || [ "$(uname -m)" = aarch64 ]; then
        case "$(uname -s)" in
            Darwin) qemu-system-aarch64 -accel help 2>/dev/null | grep -q hvf && ACCEL=hvf ;;
            Linux) [ -w /dev/kvm ] && ACCEL=kvm ;;
        esac
    fi
fi
if [ "$ACCEL" = tcg ]; then CPU=max; else CPU=host; fi

QEMU=qemu-system-aarch64
DISPLAY_ARG="${ORANGE_ARM_DISPLAY:-}"
if [ -z "$DISPLAY_ARG" ]; then
    if [ "$(uname -s)" = Darwin ]; then
        # As the x86 preview (scripts/run-desktop.sh): a sharp full-screen
        # window on a Retina screen, the guest's picture drawn at the
        # screen's own size (below). Peel draws the pointer, so the Mac's
        # is hidden. QEMU runs from a small app bundle that keeps the
        # entitlement Apple's Hypervisor requires.
        DISPLAY_ARG=cocoa,show-cursor=off,full-screen=on,zoom-to-fit=on,zoom-interpolation=on
        # The Mac's real Wi-Fi, battery, volume and so on.
        . ./scripts/mac-bridge.sh
        trap bridge_stop EXIT INT TERM
        bridge_prepare
        if [ -n "$BRIDGE_DIR" ]; then
            # One argument a line; none of them holds a line break.
            while IFS= read -r argument; do set -- "$@" "$argument"; done <<ARGUMENTS
$(bridge_arguments virtio-serial-device,id=orangebus,max_ports=2)
ARGUMENTS
        fi
        # Sound through the Mac's output (the guest's /dev/audio).
        # One stream: playing. A second one would open the microphone.
        set -- -audiodev coreaudio,id=snd0 -device virtio-sound-device,audiodev=snd0,streams=1 "$@"
        PREVIEW="build/OrangeOS Arm Preview.app/Contents/MacOS/orange-qemu"
        [ -x "$PREVIEW" ] || sh host/macos/bundle-preview.sh arm64 >/dev/null
        firmware="$(dirname "$(dirname "$(readlink -f "$(command -v qemu-system-aarch64)" 2>/dev/null || command -v qemu-system-aarch64)")")/share/qemu"
        if [ -x "$PREVIEW" ] && [ -d "$firmware" ]; then
            QEMU="$PREVIEW"
            set -- -L "$firmware" "$@"
        fi
    else
        DISPLAY_ARG=gtk
    fi
fi

# The computer's time zone, and the picture size its screen shows pixel for
# pixel in full screen, so that nothing is stretched: a stretched picture is
# a soft one. On a MacBook with a camera notch a full-screen window starts
# below the menu bar (the space macOS reserves is a point more than the bar).
BOOTARGS=""
offset="$(date +%z)"
minutes=$(( (1${offset#?} / 100 - 100) * 60 + (1${offset#?} % 100) ))
case "$offset" in -*) minutes="-$minutes" ;; esac
zone="$(readlink /etc/localtime 2>/dev/null | sed -n 's|.*/zoneinfo/||p')"
BOOTARGS="zone=$minutes,$zone"
if [ -n "${ORANGE_SCREEN:-}" ]; then
    BOOTARGS="$BOOTARGS screen=$ORANGE_SCREEN"
elif [ "$(uname -s)" = Darwin ] && [ "${DISPLAY_ARG#cocoa}" != "$DISPLAY_ARG" ]; then
    size="$(osascript -l JavaScript -e 'ObjC.import("AppKit"); var s = $.NSScreen.mainScreen, k = s.backingScaleFactor; var f = s.frame, v = s.visibleFrame, top = s.safeAreaInsets.top; if (top > 0) top = Math.max(top, f.origin.y + f.size.height - v.origin.y - v.size.height - 1); (f.size.width * k) + "x" + ((f.size.height - top) * k)' 2>/dev/null || true)"
    case "$size" in *[!0-9x]* | "") ;; *) BOOTARGS="$BOOTARGS screen=$size" ;; esac
fi

echo "run-arm: $ACCEL, $CPU processor model, $BOOTARGS" >&2
set -- \
    -M virt,gic-version=3 -accel "$ACCEL" -cpu "$CPU" \
    -smp "${ORANGE_VM_CPUS:-4}" -m "${ORANGE_VM_MEMORY:-3072}" \
    -global virtio-mmio.force-legacy=false -device virtio-gpu-device \
    -display "$DISPLAY_ARG" -serial stdio \
    -drive id=disk0,file="$DISK",format=raw,if=none,snapshot=$SNAPSHOT \
    -device virtio-blk-device,drive=disk0 \
    -netdev user,id=n0 -device virtio-net-device,netdev=n0 \
    -device virtio-keyboard-device -device "$POINTER" $DATA_ARGS \
    -rtc base=utc,clock=host -kernel "$KERNEL" -append "$BOOTARGS" "$@"
if [ -z "${BRIDGE_DIR:-}" ]; then
    exec "$QEMU" "$@"
fi
# With the companion this script stays, to stop it when the machine ends.
"$QEMU" "$@" <&0 &
qemu_pid=$!
bridge_start
wait "$qemu_pid"
