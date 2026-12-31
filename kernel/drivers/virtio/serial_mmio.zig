//! The host bridge's channel on Arm: virtio-serial on the memory-mapped
//! transport the other Arm drivers use. serial.zig speaks the protocol
//! over it.
//!
//! QEMU hands the per-launch credential over in fw_cfg, as on a PC, here
//! through memory-mapped registers the device tree names.
const std = @import("std");
const arch = @import("../../arch/arch.zig");
const mmio = @import("mmio.zig");

pub const Error = error{ InvalidDevice, InvalidQueue, OutOfMemory };
pub const PACKET = 512;
const BUFFERS = 32;
const F_MULTIPORT: u64 = 1 << 1;

var device: ?mmio.Device = null;
pub var credential: [64]u8 = undefined;

/// One direction of one port: buffers of a packet each.
const Lane = struct {
    queue: mmio.Queue = undefined,
    memory: mmio.Dma = undefined,
    incoming: bool = false,
    slot_of: [128]u16 = undefined,
    busy: [BUFFERS]bool = [_]bool{false} ** BUFFERS,
    // A received packet not read to its end yet.
    held: ?u16 = null,
    held_len: usize = 0,
    held_pos: usize = 0,

    fn buffer(self: *Lane, slot: usize) *[PACKET]u8 {
        return self.memory.bytes[slot * PACKET ..][0..PACKET];
    }
    fn post(self: *Lane, slot: u16, len: u32) Error!void {
        const id = self.queue.submit(&.{.{ .phys = self.memory.phys + @as(u64, slot) * PACKET, .len = len, .device_writes = self.incoming }}) orelse return Error.InvalidQueue;
        self.slot_of[id] = slot;
        self.busy[slot] = true;
    }
};
/// By queue number; 0 and 1 belong to the unused console port.
var lanes: [6]Lane = [_]Lane{.{}} ** 6;

/// The device found while the machine's virtio slots were scanned.
pub fn adopt(dev: mmio.Device) void {
    if (device == null) device = dev;
}

pub fn open() bool {
    const dev = device orelse return false;
    if (!loadCredential()) return false;
    const agreed = dev.begin(F_MULTIPORT) catch return false;
    if (agreed & F_MULTIPORT == 0) {
        close();
        return false;
    }
    for (2..lanes.len) |i| {
        const lane = &lanes[i];
        lane.queue = dev.queue(@intCast(i), BUFFERS) catch return false;
        lane.memory = mmio.Dma.alloc(2) catch return false; // 16 KB = 32 packets
        lane.incoming = i % 2 == 0;
    }
    dev.ready();
    for (2..lanes.len) |i| if (lanes[i].incoming) {
        for (0..lanes[i].queue.size) |slot| lanes[i].post(@intCast(slot), PACKET) catch return false;
        dev.notify(@intCast(i));
    };
    return true;
}

pub fn close() void {
    if (device) |dev| dev.reset();
}

pub fn send(queue: u16, bytes: []const u8) Error!bool {
    const lane = &lanes[queue];
    while (lane.queue.poll()) |done| lane.busy[lane.slot_of[done.id]] = false;
    for (0..lane.queue.size) |slot| {
        if (lane.busy[slot]) continue;
        @memcpy(lane.buffer(slot)[0..bytes.len], bytes);
        try lane.post(@intCast(slot), @intCast(bytes.len));
        device.?.notify(queue);
        return true;
    }
    return false;
}

pub fn receive(queue: u16, out: []u8) Error!usize {
    const lane = &lanes[queue];
    if (lane.held == null) {
        const done = lane.queue.poll() orelse return 0;
        if (done.written > PACKET) return Error.InvalidQueue;
        lane.held = lane.slot_of[done.id];
        lane.held_len = done.written;
        lane.held_pos = 0;
    }
    const slot = lane.held.?;
    const n = @min(out.len, lane.held_len - lane.held_pos);
    @memcpy(out[0..n], lane.buffer(slot)[lane.held_pos..][0..n]);
    lane.held_pos += n;
    if (lane.held_pos == lane.held_len) {
        lane.held = null;
        try lane.post(slot, PACKET);
        device.?.notify(queue);
    }
    return n;
}

// ── fw_cfg ──────────────────────────────────────────────────────────────────

/// Bytes come one at a time from the data register (offset 0); the item is
/// chosen by a big-endian write to the selector (offset 8).
const FwCfg = struct {
    base: u64,

    fn select(self: FwCfg, key: u16) void {
        @as(*volatile u16, @ptrFromInt(self.base + 8)).* = @byteSwap(key);
        arch.io.barrier();
    }
    fn read(self: FwCfg, out: []u8) void {
        for (out) |*b| b.* = @as(*volatile u8, @ptrFromInt(self.base)).*;
    }
};

/// The private launch file opt/orange/session, 64 hexadecimal digits. It is
/// not part of the disk or the source, and never logged. Without it the
/// bridge does not start.
fn loadCredential() bool {
    const base = arch.boot.fw_cfg_base orelse return false;
    const fw: FwCfg = .{ .base = @import("../../mm/pmm.zig").physToVirt(base) };
    var signature: [4]u8 = undefined;
    fw.select(0);
    fw.read(&signature);
    if (!std.mem.eql(u8, &signature, "QEMU")) return false;
    var count_bytes: [4]u8 = undefined;
    fw.select(0x19);
    fw.read(&count_bytes);
    const count = std.mem.readInt(u32, &count_bytes, .big);
    if (count > 128) return false;
    for (0..count) |_| {
        var entry: [64]u8 = undefined;
        fw.read(&entry);
        if (!std.mem.eql(u8, std.mem.sliceTo(entry[8..64], 0), "opt/orange/session")) continue;
        if (std.mem.readInt(u32, entry[0..4], .big) != credential.len) return false;
        fw.select(std.mem.readInt(u16, entry[4..6], .big));
        fw.read(&credential);
        for (credential) |b| if (!((b >= '0' and b <= '9') or (b >= 'a' and b <= 'f'))) return false;
        return true;
    }
    return false;
}
