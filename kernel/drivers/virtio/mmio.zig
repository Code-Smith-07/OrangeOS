//! virtio over memory-mapped registers (version 2), shared by the virtio
//! drivers: finding a device, agreeing features, and split virtqueues.
//!
//! Paravirtual devices are what makes a virtual machine fast: instead of
//! pretending to be a real disk controller or network card, whose registers
//! the host must emulate one access at a time, the guest puts requests in
//! ordinary memory and tells the host once. Arm machines (QEMU "virt", and
//! the hypervisors after it) offer them on this transport.
//!
//! Queues live in pages from the physical allocator and are never freed:
//! a device keeps its queues for the life of the system. Completions are
//! polled; interrupts come later.

const std = @import("std");
const pmm = @import("../../mm/pmm.zig");
const io = @import("../../arch/arch.zig").io;

pub const MAGIC_VALUE: u32 = 0x7472_6976; // "virt"

pub const ID_NET: u32 = 1;
pub const ID_BLOCK: u32 = 2;
pub const ID_CONSOLE: u32 = 3;
pub const ID_GPU: u32 = 16;
pub const ID_INPUT: u32 = 18;
pub const ID_SOUND: u32 = 25;

const MAGIC = 0x000;
const VERSION = 0x004;
const DEVICE_ID = 0x008;
const DEVICE_FEATURES = 0x010;
const DEVICE_FEATURES_SEL = 0x014;
const DRIVER_FEATURES = 0x020;
const DRIVER_FEATURES_SEL = 0x024;
const QUEUE_SEL = 0x030;
const QUEUE_NUM_MAX = 0x034;
const QUEUE_NUM = 0x038;
const QUEUE_READY = 0x044;
const QUEUE_NOTIFY = 0x050;
const INTERRUPT_STATUS = 0x060;
const INTERRUPT_ACK = 0x064;
const STATUS = 0x070;
const QUEUE_DESC = 0x080;
const QUEUE_DRIVER = 0x090;
const QUEUE_DEVICE = 0x0A0;
pub const CONFIG = 0x100;

const STATUS_ACKNOWLEDGE: u32 = 1;
const STATUS_DRIVER: u32 = 2;
const STATUS_DRIVER_OK: u32 = 4;
const STATUS_FEATURES_OK: u32 = 8;

/// Feature bit 32: a "version 1" (modern) device. Always required.
pub const F_VERSION_1: u64 = 1 << 32;

pub const Error = error{ NotFound, Refused, OutOfMemory, QueueTooSmall };

pub const Device = struct {
    /// Kernel address of the registers.
    base: u64,
    id: u32,

    pub fn reg(self: Device, offset: u64) *volatile u32 {
        return @ptrFromInt(self.base + offset);
    }

    pub fn config8(self: Device, offset: u64) u8 {
        return @as(*volatile u8, @ptrFromInt(self.base + CONFIG + offset)).*;
    }
    pub fn config32(self: Device, offset: u64) u32 {
        return @as(*volatile u32, @ptrFromInt(self.base + CONFIG + offset)).*;
    }
    pub fn setConfig8(self: Device, offset: u64, value: u8) void {
        @as(*volatile u8, @ptrFromInt(self.base + CONFIG + offset)).* = value;
    }

    /// Reset the device and agree on features: `wanted` that the device
    /// offers, plus VERSION_1. Returns what was agreed.
    pub fn begin(self: Device, wanted: u64) Error!u64 {
        self.reg(STATUS).* = 0;
        self.reg(STATUS).* = STATUS_ACKNOWLEDGE;
        self.reg(STATUS).* = STATUS_ACKNOWLEDGE | STATUS_DRIVER;
        self.reg(DEVICE_FEATURES_SEL).* = 0;
        var offered: u64 = self.reg(DEVICE_FEATURES).*;
        self.reg(DEVICE_FEATURES_SEL).* = 1;
        offered |= @as(u64, self.reg(DEVICE_FEATURES).*) << 32;
        if (offered & F_VERSION_1 == 0) return Error.Refused;
        const agreed = (offered & wanted) | F_VERSION_1;
        self.reg(DRIVER_FEATURES_SEL).* = 0;
        self.reg(DRIVER_FEATURES).* = @truncate(agreed);
        self.reg(DRIVER_FEATURES_SEL).* = 1;
        self.reg(DRIVER_FEATURES).* = @truncate(agreed >> 32);
        self.reg(STATUS).* = STATUS_ACKNOWLEDGE | STATUS_DRIVER | STATUS_FEATURES_OK;
        if (self.reg(STATUS).* & STATUS_FEATURES_OK == 0) return Error.Refused;
        return agreed;
    }

    /// Stop the device; it forgets its queues.
    pub fn reset(self: Device) void {
        self.reg(STATUS).* = 0;
    }

    /// The device may start using its queues.
    pub fn ready(self: Device) void {
        self.reg(STATUS).* = STATUS_ACKNOWLEDGE | STATUS_DRIVER | STATUS_FEATURES_OK | STATUS_DRIVER_OK;
    }

    pub fn notify(self: Device, which: u16) void {
        io.barrier();
        self.reg(QUEUE_NOTIFY).* = which;
    }

    /// Clear whatever interrupt the device raised (completions are polled).
    pub fn acknowledge(self: Device) void {
        const pending = self.reg(INTERRUPT_STATUS).*;
        if (pending != 0) self.reg(INTERRUPT_ACK).* = pending;
    }

    /// Set up queue `index` with `size` entries (a power of two, at most
    /// 128 here so each part fits in one page).
    pub fn queue(self: Device, index: u16, size: u16) Error!Queue {
        self.reg(QUEUE_SEL).* = index;
        const max = self.reg(QUEUE_NUM_MAX).*;
        if (max == 0) return Error.NotFound;
        const n: u16 = @intCast(@min(size, max, 128));
        if (n < 2) return Error.QueueTooSmall;
        const desc_phys = pmm.allocPageZeroed() catch return Error.OutOfMemory;
        const ring_phys = pmm.allocPageZeroed() catch return Error.OutOfMemory;
        var q: Queue = .{
            .index = index,
            .size = n,
            .desc = @ptrFromInt(pmm.physToVirt(desc_phys)),
            .avail = @ptrFromInt(pmm.physToVirt(ring_phys)),
            .used = @ptrFromInt(pmm.physToVirt(ring_phys + 2048)),
        };
        for (0..n) |i| q.desc[i].next = @intCast((i + 1) % n);
        q.free_head = 0;
        q.free_count = n;
        self.reg(QUEUE_NUM).* = n;
        setAddress(self, QUEUE_DESC, desc_phys);
        setAddress(self, QUEUE_DRIVER, ring_phys);
        setAddress(self, QUEUE_DEVICE, ring_phys + 2048);
        self.reg(QUEUE_READY).* = 1;
        return q;
    }

    fn setAddress(self: Device, offset: u64, phys: u64) void {
        self.reg(offset).* = @truncate(phys);
        self.reg(offset + 4).* = @truncate(phys >> 32);
    }
};

/// Is there a modern virtio device at this (kernel-mapped) address?
pub fn probe(base: u64) ?Device {
    const d: Device = .{ .base = base, .id = 0 };
    if (d.reg(MAGIC).* != MAGIC_VALUE or d.reg(VERSION).* != 2) return null;
    const id = d.reg(DEVICE_ID).*;
    if (id == 0) return null; // an empty slot
    return .{ .base = base, .id = id };
}

pub const Descriptor = extern struct { address: u64, length: u32, flags: u16, next: u16 };
const D_NEXT: u16 = 1;
const D_WRITE: u16 = 2;

/// One piece of a request: physical address, length, and whether the
/// device writes it (the device only reads it otherwise).
pub const Part = struct { phys: u64, len: u32, device_writes: bool };

pub const Queue = struct {
    index: u16,
    size: u16,
    desc: [*]volatile Descriptor,
    /// flags, index, ring[size]
    avail: [*]volatile u16,
    /// flags, index, then {id: u32, len: u32}[size]
    used: [*]volatile u32,
    free_head: u16 = 0,
    free_count: u16 = 0,
    last_used: u16 = 0,

    /// Queue a request made of `parts`. Returns its id (the first
    /// descriptor), or null when the queue is full.
    pub fn submit(self: *Queue, parts: []const Part) ?u16 {
        if (parts.len == 0 or parts.len > self.free_count) return null;
        const head = self.free_head;
        var at = head;
        for (parts, 0..) |part, i| {
            const d = &self.desc[at];
            d.address = part.phys;
            d.length = part.len;
            var flags: u16 = if (part.device_writes) D_WRITE else 0;
            if (i + 1 < parts.len) flags |= D_NEXT;
            d.flags = flags;
            if (i + 1 < parts.len) at = d.next;
        }
        self.free_head = self.desc[at].next;
        self.free_count -= @intCast(parts.len);
        const avail_index = self.avail[1];
        self.avail[2 + avail_index % self.size] = head;
        io.barrier();
        self.avail[1] = avail_index +% 1;
        io.barrier();
        return head;
    }

    /// A finished request: its id and how many bytes the device wrote.
    pub const Done = struct { id: u16, written: u32 };

    pub fn poll(self: *Queue) ?Done {
        const used_flags_index: *volatile u16 = @ptrCast(self.used);
        const device_index = @as([*]volatile u16, @ptrCast(used_flags_index))[1];
        if (device_index == self.last_used) return null;
        io.barrier();
        const slot = self.last_used % self.size;
        const id: u16 = @truncate(self.used[1 + slot * 2]);
        const written = self.used[2 + slot * 2];
        self.last_used +%= 1;
        // Give the chain back to the free list.
        var count: u16 = 1;
        var at = id;
        while (self.desc[at].flags & D_NEXT != 0) : (count += 1) at = self.desc[at].next;
        self.desc[at].next = self.free_head;
        self.free_head = id;
        self.free_count += count;
        return .{ .id = id, .written = written };
    }
};

/// Memory a device reads or writes: physically contiguous, mapped.
pub const Dma = struct {
    phys: u64,
    bytes: [*]u8,

    pub fn alloc(order: usize) Error!Dma {
        const phys = pmm.allocOrderZeroed(order) catch return Error.OutOfMemory;
        return .{ .phys = phys, .bytes = @ptrFromInt(pmm.physToVirt(phys)) };
    }
};
