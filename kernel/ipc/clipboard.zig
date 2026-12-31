//! The clipboard: one text for the whole system (docs/design/014, M10).
//!
//! Programs copy by setting it and paste by reading it. A counter says when
//! it changed, so a program (the host agent, which keeps it in step with the
//! Mac's) can look without reading. The text lives in memory only: it is
//! never written to a disk, and a restart forgets it.

const heap = @import("../mm/heap.zig");
const spinlock = @import("../sync/spinlock.zig");

pub const MAX: usize = 256 * 1024;

var lock: spinlock.SpinLock = .{};
var text: ?[*]u8 = null;
var length: usize = 0;
/// Counts changes; starts at 0 (never set) and skips it when it wraps.
var serial: u31 = 0;

pub const State = struct { serial: u31, length: usize };

pub fn state() State {
    const held = spinlock.acquireIrqSave(&lock);
    defer spinlock.releaseIrqRestore(&lock, held);
    return .{ .serial = serial, .length = length };
}

/// Take over `bytes` (from heap.alloc) as the new text; null empties it.
pub fn replace(bytes: ?[*]u8, count: usize) u31 {
    const held = spinlock.acquireIrqSave(&lock);
    const old = text;
    text = bytes;
    length = if (bytes != null) count else 0;
    serial +%= 1;
    if (serial == 0) serial = 1;
    const now = serial;
    spinlock.releaseIrqRestore(&lock, held);
    if (old) |o| heap.free(o);
    return now;
}

/// Copy from `offset` on into a kernel buffer; how much was copied.
pub fn read(offset: usize, out: []u8) usize {
    const held = spinlock.acquireIrqSave(&lock);
    defer spinlock.releaseIrqRestore(&lock, held);
    const from = text orelse return 0;
    if (offset >= length) return 0;
    const n = @min(out.len, length - offset);
    @memcpy(out[0..n], from[offset..][0..n]);
    return n;
}
