//! virtio-net: the virtual machine's network card.
//!
//! Same interface as the e1000 driver, so the network stack does not care
//! which one it has (drivers/net/nic.zig). Receive buffers are posted
//! up front and polled by the network thread, as with the e1000.

const std = @import("std");
const mmio = @import("mmio.zig");
const io = @import("../../arch/arch.zig").io;

pub const Error = error{ NoDevice, TooLarge, TxTimeout };

const F_MAC: u64 = 1 << 5;
const F_STATUS: u64 = 1 << 16;
/// virtio_net_hdr with num_buffers (always present on modern devices).
const HEADER = 12;
const FRAME_MAX = 1514;
const SLOT = 2048; // one buffer: header then frame
const RX_SLOTS = 32;
const TX_SLOTS = 16;

var dev: mmio.Device = undefined;
var rx: mmio.Queue = undefined;
var tx: mmio.Queue = undefined;
var rx_memory: mmio.Dma = undefined; // RX_SLOTS * SLOT
var tx_memory: mmio.Dma = undefined; // TX_SLOTS * SLOT
var rx_slot_of: [128]u16 = undefined; // descriptor id -> slot
var tx_busy: [TX_SLOTS]bool = [_]bool{false} ** TX_SLOTS;
var tx_slot_of: [128]u16 = undefined;
var mac: [6]u8 = .{ 0x52, 0x54, 0x00, 0x12, 0x34, 0x56 };
var present = false;
var has_status = false;
var sent: u64 = 0;
var received: u64 = 0;

fn postReceive(slot: u16) void {
    const id = rx.submit(&.{.{ .phys = rx_memory.phys + @as(u64, slot) * SLOT, .len = SLOT, .device_writes = true }}) orelse return;
    rx_slot_of[id] = slot;
}

pub fn init(device: mmio.Device) bool {
    if (present) return false;
    dev = device;
    const agreed = dev.begin(F_MAC | F_STATUS) catch return false;
    rx = dev.queue(0, RX_SLOTS) catch return false;
    tx = dev.queue(1, TX_SLOTS) catch return false;
    rx_memory = mmio.Dma.alloc(4) catch return false; // 64 KB
    tx_memory = mmio.Dma.alloc(3) catch return false; // 32 KB
    if (agreed & F_MAC != 0) {
        for (&mac, 0..) |*b, i| b.* = dev.config8(i);
    }
    has_status = agreed & F_STATUS != 0;
    dev.ready();
    for (0..RX_SLOTS) |slot| postReceive(@intCast(slot));
    dev.notify(0);
    present = true;
    return true;
}

pub fn isPresent() bool {
    return present;
}
pub fn model() []const u8 {
    return "virtio-net";
}
pub fn macAddress() [6]u8 {
    return mac;
}
pub fn linkUp() bool {
    if (!present) return false;
    // Config offset 6: status, bit 0 = link up.
    return !has_status or dev.config8(6) & 1 != 0;
}

fn reclaimSent() void {
    while (tx.poll()) |done| tx_busy[tx_slot_of[done.id]] = false;
}

pub fn send(frame: []const u8) Error!void {
    if (!present) return Error.NoDevice;
    if (frame.len > FRAME_MAX) return Error.TooLarge;
    var spins: u64 = 0;
    var slot: u16 = 0;
    while (true) : (spins += 1) {
        reclaimSent();
        if (std.mem.indexOfScalar(bool, &tx_busy, false)) |free| {
            slot = @intCast(free);
            break;
        }
        if (spins > 50_000_000) return Error.TxTimeout;
        io.pause();
    }
    const at = tx_memory.bytes + @as(usize, slot) * SLOT;
    @memset(at[0..HEADER], 0);
    @memcpy(at[HEADER..][0..frame.len], frame);
    const id = tx.submit(&.{.{ .phys = tx_memory.phys + @as(u64, slot) * SLOT, .len = @intCast(HEADER + frame.len), .device_writes = false }}) orelse return Error.TxTimeout;
    tx_slot_of[id] = slot;
    tx_busy[slot] = true;
    dev.notify(1);
    sent += 1;
}

/// The next received frame, copied into `out`, or null.
pub fn receive(out: []u8) ?usize {
    if (!present) return null;
    const done = rx.poll() orelse return null;
    dev.acknowledge();
    const slot = rx_slot_of[done.id];
    defer {
        postReceive(slot);
        dev.notify(0);
    }
    if (done.written <= HEADER) return null;
    const len = @min(done.written - HEADER, out.len);
    const at = rx_memory.bytes + @as(usize, slot) * SLOT + HEADER;
    @memcpy(out[0..len], at[0..len]);
    received += 1;
    return len;
}

pub fn stats() struct { sent: u64, received: u64 } {
    return .{ .sent = sent, .received = received };
}
