//! The local time zone: an offset from UTC in minutes and, for programs
//! that know zones by name (the browser), its tz database name. The launcher
//! can give it at start (Arm, "zone=60,Europe/Berlin" in the boot arguments)
//! and the host companion keeps it current, so a Mac that travels, or whose
//! clocks change, takes Orange OS with it. Nothing until one of them has.
const std = @import("std");
const sync = @import("../sync/spinlock.zig");

pub const MAX_NAME = 48;
var lock: sync.SpinLock = .{};
var known = false;
var minutes: i32 = 0;
var name_buf: [MAX_NAME]u8 = undefined;
var name_len: usize = 0;

/// False, and no change, for an offset or name no zone has.
pub fn valid(offset: i64, zone: []const u8) bool {
    if (offset < -720 or offset > 840 or zone.len > MAX_NAME) return false;
    for (zone) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "/_+-", c) == null) return false;
    return true;
}

pub fn set(offset: i64, zone: []const u8) bool {
    if (!valid(offset, zone)) return false;
    const irq = sync.acquireIrqSave(&lock);
    defer sync.releaseIrqRestore(&lock, irq);
    minutes = @intCast(offset);
    @memcpy(name_buf[0..zone.len], zone);
    name_len = zone.len;
    known = true;
    return true;
}

pub fn offsetMinutes() ?i32 {
    const irq = sync.acquireIrqSave(&lock);
    defer sync.releaseIrqRestore(&lock, irq);
    return if (known) minutes else null;
}

pub fn name(out: *[MAX_NAME]u8) []const u8 {
    const irq = sync.acquireIrqSave(&lock);
    defer sync.releaseIrqRestore(&lock, irq);
    @memcpy(out[0..name_len], name_buf[0..name_len]);
    return out[0..name_len];
}
