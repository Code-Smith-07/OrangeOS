#!/bin/sh
# Run the already-built Daybreak desktop, full screen on a Mac.
#
# On an Apple Silicon Mac this starts the Arm system (scripts/run-arm.sh),
# which runs directly on the processor, with the same data disk: documents,
# settings and cookies are the ones the PC system saved. ORANGE_ARCH=x86_64
# starts the PC system instead, emulated and much slower. On other computers
# it starts the PC system.
#
# The OrangeOS Companion starts with it (scripts/mac-bridge.sh), so the menu
# bar, Control Center and Settings show and change the Mac's real hardware.
set -eu
cd "$(dirname "$0")/.."
if [ "$(uname -s)-$(uname -m)" = Darwin-arm64 ] && [ "${ORANGE_ARCH:-arm64}" = arm64 ]; then
    if [ -f zig-out/bin/kernel-arm64.elf ] && [ -f build/arm64-disk.img ]; then
        [ -f build/data.img ] && export ORANGE_ARM_DATA="${ORANGE_ARM_DATA:-build/data.img}"
        exec sh scripts/run-arm.sh "$@"
    fi
    echo "Build first: zig build arm -Dwpe-probes && ORANGE_WPE_PROBES=1 scripts/mkdisk-arm.sh" >&2
    exit 1
fi
. ./scripts/vm-profile.sh
if [ ! -f build/orange.iso ] || [ ! -f build/disk.img ] || [ ! -f build/data.img ]; then
    echo "Build first: zig build && ./scripts/mkdisk.sh" >&2
    exit 1
fi

. ./scripts/mac-bridge.sh
trap bridge_stop EXIT INT TERM

QEMU=qemu-system-x86_64
if [ "$(uname -s)" = Darwin ]; then
    # A sharp picture on a Retina screen: QEMU runs from a small app bundle
    # that tells macOS it draws at full resolution (host/macos), and the
    # guest's 2560x1600 picture is scaled smoothly when it has to be scaled
    # at all (on a 13-inch MacBook Air it maps one to one).
    if [ ! -x "build/OrangeOS Preview.app/Contents/MacOS/orange-qemu" ]; then
        sh host/macos/bundle-preview.sh >/dev/null
    fi
    firmware="$(dirname "$(dirname "$(readlink -f "$(command -v qemu-system-x86_64)" 2>/dev/null || command -v qemu-system-x86_64)")")/share/qemu"
    if [ -f "$firmware/bios-256k.bin" ]; then
        QEMU="build/OrangeOS Preview.app/Contents/MacOS/orange-qemu"
        set -- -L "$firmware" "$@"
    fi
    # Sound through the Mac's output (the guest's /dev/audio).
    set -- -display cocoa,show-cursor=off,full-screen=on,zoom-to-fit=on,zoom-interpolation=on \
        -audiodev coreaudio,id=snd0 -device intel-hda -device hda-output,audiodev=snd0 "$@"
    bridge_prepare
    if [ -n "$BRIDGE_DIR" ]; then
        # One argument a line; none of them holds a line break.
        while IFS= read -r argument; do set -- "$@" "$argument"; done <<ARGUMENTS
$(bridge_arguments virtio-serial-pci,id=orangebus,disable-modern=on,max_ports=2)
ARGUMENTS
    fi
fi

"$QEMU" \
    -M q35 -m "${ORANGE_VM_RAM:-3G}" -smp "${ORANGE_VM_CPUS:-2}" \
    -rtc base=utc,clock=host -cdrom build/orange.iso -boot d \
    -drive id=disk0,file=build/disk.img,format=raw,if=none \
    -device ahci,id=ahci -device ide-hd,drive=disk0,bus=ahci.0 \
    -drive id=data0,file=build/data.img,format=raw,if=none \
    -device ide-hd,drive=data0,bus=ahci.1 \
    -netdev user,id=n0 -device e1000,netdev=n0 \
    -serial stdio -no-reboot -no-shutdown "$@" &
qemu_pid=$!

bridge_start
wait "$qemu_pid"
