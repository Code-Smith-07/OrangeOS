//! The host bridge: one named, opt-in port to the Mac companion over QEMU's
//! virtio-serial, polled. No direct Mac hardware access.
//!
//! The protocol is here; the way to the device differs: legacy PCI on a PC
//! (serial_pci.zig), memory-mapped virtio on Arm (serial_mmio.zig).
const std = @import("std");
const arch = @import("../../arch/arch.zig");
const sync = @import("../../sync/spinlock.zig");
const console = @import("../../console.zig");
const link = if (arch.is_x86) @import("serial_pci.zig") else @import("serial_mmio.zig");

const PACKET = link.PACKET;
const Error = link.Error;
var lock: sync.SpinLock = .{};
var present = false;
var named = false;
var host_open = false;
var generation: u32 = 1;
// QEMU reserves port 0 for virtconsole; named serial port 1 uses queues 4/5.

fn control(event: u16, value: u16) Error!void {
    var message = [_]u8{0} ** 8;
    std.mem.writeInt(u32, message[0..4], if (event == 0) 0 else 1, .little);
    std.mem.writeInt(u16, message[4..6], event, .little);
    std.mem.writeInt(u16, message[6..8], value, .little);
    if (!try link.send(3, &message)) return error.InvalidQueue;
}

fn fail() void {
    link.close();
    present = false;
    host_open = false;
    named = false;
    generation +%= 1;
}

pub fn init() void {
    if (!link.open()) return;
    control(0, 1) catch {
        fail();
        return;
    }; // DEVICE_READY
    present = true;
    console.ok("host bridge: virtio-serial queues ready (read-only prototype)", .{});
}

fn poll() void {
    if (!present) return;
    var message: [PACKET]u8 = undefined;
    for (0..64) |_| {
        const n = link.receive(2, &message) catch {
            fail();
            return;
        };
        if (n == 0) break;
        if (n < 8) {
            fail();
            return;
        }
        const id = std.mem.readInt(u32, message[0..4], .little);
        const event = std.mem.readInt(u16, message[4..6], .little);
        const value = std.mem.readInt(u16, message[6..8], .little);
        if (id != 1) continue; // Only the explicitly configured named port.
        switch (event) {
            1 => control(3, 1) catch {
                fail();
                return;
            }, // PORT_READY
            2 => {
                fail();
                return;
            },
            6 => {
                const open = value == 1;
                if (host_open != open) generation +%= 1;
                host_open = open;
            },
            7 => {
                named = std.mem.eql(u8, std.mem.sliceTo(message[8..n], 0), "org.orange.host");
                control(6, @intFromBool(named)) catch {
                    fail();
                    return;
                };
            },
            else => {},
        }
    }
}

/// Serialized under IRQ-safe lock. Nonblocking; max 512 bytes per call.
pub fn operation(op: u64, bytes: []u8) i64 {
    const state = sync.acquireIrqSave(&lock);
    defer sync.releaseIrqRestore(&lock, state);
    poll();
    if (!present) return -19;
    if (op == 2) return (@as(i64, generation) << 8) | 1 | (if (named and host_open) @as(i64, 2) else 0);
    if (op == 3) {
        if (bytes.len != 64) return -22;
        @memcpy(bytes, &link.credential);
        return 64;
    }
    if (!named or !host_open) return -11;
    if (bytes.len == 0 or bytes.len > PACKET) return -22;
    if (op == 0) return @intCast(link.receive(4, bytes) catch {
        fail();
        return -5;
    });
    if (op == 1) return if (link.send(5, bytes) catch {
        fail();
        return -5;
    }) @intCast(bytes.len) else -11;
    return -22;
}
