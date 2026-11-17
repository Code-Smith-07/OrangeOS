#!/bin/sh
# Local wrapper around the already installed QEMU; no downloaded executable.
# A real app identity makes the VM addressable by macOS window/accessibility UI.
#
#   bundle-preview.sh          build/OrangeOS Preview.app (x86 QEMU)
#   bundle-preview.sh arm64    build/OrangeOS Arm Preview.app (Arm QEMU,
#                              keeps the entitlement Apple's Hypervisor needs)
set -eu
PREVIEW_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
if [ "${1:-}" = arm64 ]; then
    PREVIEW_APP="$PREVIEW_ROOT/../../build/OrangeOS Arm Preview.app"
    PREVIEW_QEMU="$(command -v qemu-system-aarch64)"
    mkdir -p "$PREVIEW_APP/Contents/MacOS"
    sed -e 's/org.orangeos.qemu-preview/org.orangeos.qemu-preview-arm/' \
        -e 's/<string>OrangeOS Preview</<string>OrangeOS Arm Preview</' \
        "$PREVIEW_ROOT/QemuPreview.plist" > "$PREVIEW_APP/Contents/Info.plist"
    cp "$PREVIEW_QEMU" "$PREVIEW_APP/Contents/MacOS/orange-qemu"
    codesign --force --sign - --entitlements "$PREVIEW_ROOT/hypervisor.entitlements" "$PREVIEW_APP"
else
    PREVIEW_APP="$PREVIEW_ROOT/../../build/OrangeOS Preview.app"
    PREVIEW_QEMU="$(command -v qemu-system-x86_64)"
    mkdir -p "$PREVIEW_APP/Contents/MacOS"
    cp "$PREVIEW_ROOT/QemuPreview.plist" "$PREVIEW_APP/Contents/Info.plist"
    cp "$PREVIEW_QEMU" "$PREVIEW_APP/Contents/MacOS/orange-qemu"
    codesign --force --sign - "$PREVIEW_APP"
fi
echo "Preview bundle: $PREVIEW_APP"
