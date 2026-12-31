# The OrangeOS Companion beside the virtual machine (sourced, not run).
#
# On a Mac the companion shows OrangeOS the Mac's real Wi-Fi, Bluetooth,
# battery, brightness and sound (host/macos/README.md), over a private
# virtio-serial channel with a fresh key for each run; nothing is opened to
# the network. Shared by run-desktop.sh (PC system) and run-arm.sh (Arm).
#
#   bridge_prepare        make the key; sets BRIDGE_DIR ("" without a bridge)
#   bridge_arguments DEV  the QEMU arguments, one a line, for the serial
#                         device DEV
#   bridge_start          start the companion once QEMU has made the channel
#   bridge_stop           stop it and remove the key
#
# ORANGE_BRIDGE=0 runs without it (the indicators then show "?").
# ORANGE_GRANTS lists the controls OrangeOS may use from the start (default
# sound,brightness,wifi,bluetooth,clipboard); each is ticked in the companion's menu
# and can be switched off there. ORANGE_GRANTS=none starts with none.
BRIDGE_DIR=""
COMPANION_PID=""

bridge_prepare() {
    [ "$(uname -s)" = Darwin ] && [ "${ORANGE_BRIDGE:-1}" != 0 ] || return 0
    # Built when missing, and again when its source is newer.
    companion="build/OrangeOS Companion.app/Contents/MacOS/orange-host"
    if [ ! -x "$companion" ] || [ -n "$(find host/macos/Sources host/macos/Package.swift host/macos/bundle.sh -newer "$companion" -print | head -1)" ]; then
        sh host/macos/bundle.sh >/dev/null || return 0
    fi
    BRIDGE_DIR="$(mktemp -d /tmp/orange-run-XXXXXX)"
    chmod 700 "$BRIDGE_DIR"
    (umask 077 && head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$BRIDGE_DIR/key")
}

bridge_arguments() {
    printf '%s\n' -device "$1" \
        -chardev "socket,id=orangechan,path=$BRIDGE_DIR/agent.sock,server=on,wait=off" \
        -device virtserialport,bus=orangebus.0,nr=1,chardev=orangechan,name=org.orange.host \
        -fw_cfg "name=opt/orange/session,file=$BRIDGE_DIR/key"
}

bridge_start() {
    [ -n "$BRIDGE_DIR" ] || return 0
    tries=0
    while [ ! -S "$BRIDGE_DIR/agent.sock" ] && [ "$tries" -lt 100 ]; do
        sleep 0.1
        tries=$((tries + 1))
    done
    grants="${ORANGE_GRANTS:-sound,brightness,wifi,bluetooth,clipboard}"
    if [ "$grants" = none ]; then
        "build/OrangeOS Companion.app/Contents/MacOS/orange-host" --socket "$BRIDGE_DIR/agent.sock" --token-file "$BRIDGE_DIR/key" \
            --controls > "$BRIDGE_DIR/companion.log" 2>&1 &
    else
        "build/OrangeOS Companion.app/Contents/MacOS/orange-host" --socket "$BRIDGE_DIR/agent.sock" --token-file "$BRIDGE_DIR/key" \
            --controls --grant "$grants" > "$BRIDGE_DIR/companion.log" 2>&1 &
    fi
    COMPANION_PID=$!
}

bridge_stop() {
    [ -n "$COMPANION_PID" ] && kill "$COMPANION_PID" 2>/dev/null || true
    [ -n "$BRIDGE_DIR" ] && rm -rf "$BRIDGE_DIR"
    COMPANION_PID=""
    BRIDGE_DIR=""
}
