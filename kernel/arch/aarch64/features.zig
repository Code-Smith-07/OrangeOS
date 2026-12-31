//! What this processor can do, told to programs the way Linux tells them:
//! the AT_HWCAP and AT_HWCAP2 words of a program's auxiliary vector.
//!
//! The ID registers are readable only by the kernel, so without these words
//! a library must assume the oldest Arm64 processor: OpenSSL then encrypts
//! without the AES instructions, FFmpeg decodes without the dot product
//! ones, and JavaScriptCore compiles without single-instruction atomics.
//!
//! Only features that need nothing from the kernel are reported (no SVE or
//! SME, whose registers the scheduler does not save, and no pointer
//! authentication, whose keys it does not switch).

const cpu = @import("cpu.zig");

pub const Hwcap = struct { hwcap: u64, hwcap2: u64 };

/// Four-bit field at `shift`.
fn field(register: u64, shift: u6) u4 {
    return @truncate(register >> shift);
}

/// Linux's bit numbers (arch/arm64/include/uapi/asm/hwcap.h).
pub fn decode(isar0: u64, isar1: u64, pfr0: u64) Hwcap {
    var a: u64 = 0;
    var b: u64 = 0;
    // For FP and AdvSIMD, 0 means present, 1 adds half precision, 15 absent.
    const fp = field(pfr0, 16);
    const simd = field(pfr0, 20);
    if (fp != 15) a |= 1 << 0; // fp
    if (simd != 15) a |= 1 << 1; // asimd
    if (fp == 1) a |= 1 << 9; // fphp
    if (simd == 1) a |= 1 << 10; // asimdhp
    if (field(isar0, 4) >= 1) a |= 1 << 3; // aes
    if (field(isar0, 4) >= 2) a |= 1 << 4; // pmull
    if (field(isar0, 8) >= 1) a |= 1 << 5; // sha1
    if (field(isar0, 12) >= 1) a |= 1 << 6; // sha2
    if (field(isar0, 12) >= 2) a |= 1 << 21; // sha512
    if (field(isar0, 16) >= 1) a |= 1 << 7; // crc32
    if (field(isar0, 20) >= 2) a |= 1 << 8; // atomics
    if (field(isar0, 28) >= 1) a |= 1 << 12; // asimdrdm
    if (field(isar0, 32) >= 1) a |= 1 << 17; // sha3
    if (field(isar0, 44) >= 1) a |= 1 << 20; // asimddp
    if (field(isar0, 48) >= 1) a |= 1 << 23; // asimdfhm
    if (field(isar1, 12) >= 1) a |= 1 << 13; // jscvt
    if (field(isar1, 16) >= 1) a |= 1 << 14; // fcma
    if (field(isar1, 20) >= 1) a |= 1 << 15; // lrcpc
    if (field(isar1, 32) >= 1) b |= 1 << 8; // frint
    if (field(isar1, 52) >= 1) b |= 1 << 13; // i8mm
    return .{ .hwcap = a, .hwcap2 = b };
}

pub fn hwcap() Hwcap {
    return decode(cpu.read("id_aa64isar0_el1"), cpu.read("id_aa64isar1_el1"), cpu.read("id_aa64pfr0_el1"));
}

test "the oldest Arm64 processor has floating point and SIMD only" {
    const caps = decode(0, 0, 0);
    try @import("std").testing.expectEqual(@as(u64, 0b11), caps.hwcap);
    try @import("std").testing.expectEqual(@as(u64, 0), caps.hwcap2);
}

test "each level of a field, and absent floating point" {
    const expect = @import("std").testing.expectEqual;
    // AES 1 is AES alone; 2 adds the polynomial multiply.
    try expect(@as(u64, 0b11 | 1 << 3), decode(1 << 4, 0, 0).hwcap);
    try expect(@as(u64, 0b11 | 1 << 3 | 1 << 4), decode(2 << 4, 0, 0).hwcap);
    // Atomics are reported as 2; 1 is not a defined level.
    try expect(@as(u64, 0b11), decode(1 << 20, 0, 0).hwcap);
    try expect(@as(u64, 0b11 | 1 << 8), decode(2 << 20, 0, 0).hwcap);
    try expect(@as(u64, 0), decode(0, 0, 0xFF << 16).hwcap);
    try expect(@as(u64, 1 << 8), decode(0, 1 << 32, 0).hwcap2);
}
