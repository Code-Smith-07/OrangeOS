# Shared by orange-cc and orange-c++ (sourced, not run).
# Position-independent code throughout: the build systems of glib-networking
# (a GIO module) and WebKit (libWPEWebKit) link some static libraries into
# shared objects while building, and PIC objects still link into
# OrangeOS's static programs.
if [ "${ORANGE_WPE_ARCH:-x86_64}" = aarch64 ]; then
    # Arm64 (docs/design/015): baseline Armv8-A with NEON, as build.zig's Arm programs.
    ORANGE_TARGET_FLAGS="-target aarch64-linux-musl -mcpu=generic -fno-sanitize=all -fno-stack-protector -fPIC"
else
    ORANGE_TARGET_FLAGS="-target x86_64-linux-musl -mcpu=baseline -fno-sanitize=all -fno-stack-protector -mno-red-zone -fPIC"
fi
# Meson preprocesses with "-E -P ... -c"; zig then compiles instead of
# stopping after preprocessing, as clang would. Drop -c when -E is present.
case " $* " in
*" -E "*)
    for arg in "$@"; do
        shift
        [ "$arg" = "-c" ] || set -- "$@" "$arg"
    done
    ;;
esac
