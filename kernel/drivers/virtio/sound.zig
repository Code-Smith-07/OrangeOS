//! virtio-sound: the virtual machine's sound card (playback).
//!
//! The same contract as the PC's HD Audio driver behind /dev/audio
//! (drivers/audio/sound.zig picks whichever exists): programs write 48 kHz,
//! 16-bit stereo PCM; a write blocks while a third of a second is queued.
//! Each written period travels to the host in its own buffer, which the
//! host returns once it has played it, so "queued" is simply the bytes
//! still out. Completions are collected when a program writes or asks.
//!
//! As on the PC, running dry plays silence rather than stopping: while a
//! program pauses (for up to three seconds), a service thread keeps two
//! periods of silence with the device. They are not counted as queued. A
//! program that is still writing is never interrupted by silence, however
//! little it has queued: that would be heard as a click.

const mmio = @import("mmio.zig");
const sched = @import("../../sched/sched.zig");
const spinlock = @import("../../sync/spinlock.zig");
const console = @import("../../console.zig");

const R_PCM_INFO: u32 = 0x0100;
const R_PCM_SET_PARAMS: u32 = 0x0101;
const R_PCM_PREPARE: u32 = 0x0102;
const R_PCM_START: u32 = 0x0104;
const S_OK: u32 = 0x8000;
const FMT_S16: u8 = 5;
const RATE_48000: u8 = 7;
const DIRECTION_OUTPUT: u8 = 0;

pub const FRAME_BYTES: usize = 4; // 16-bit stereo
const PERIOD = 4096; // about 21 ms
/// A third of a second, as on the PC.
const MAX_QUEUED = 16 * PERIOD;
/// More slots than full periods, because a program may write less than a
/// period at a time (10 ms blocks are common) and each write takes a slot.
const SLOTS = 64;
const HEADER = 4; // which stream; the samples follow it directly
const STATUS_AT = HEADER + PERIOD + 4; // where the device reports back
const SLOT_BYTES = PERIOD + 64; // header, data, status
/// The header and samples are one descriptor, the status another.
const DESCRIPTORS = 2;

var dev: mmio.Device = undefined;
var control: mmio.Queue = undefined;
var tx: mmio.Queue = undefined;
var command_memory: mmio.Dma = undefined; // request at 0, reply at 2048
var slots: mmio.Dma = undefined; // SLOTS * SLOT_BYTES
var slot_busy: [SLOTS]bool = [_]bool{false} ** SLOTS;
var slot_of: [128]u16 = undefined;
var slot_len: [SLOTS]u32 = [_]u32{0} ** SLOTS;
var slot_silent: [SLOTS]bool = [_]bool{false} ** SLOTS;
var last_write_ms: u64 = 0;
var service_started = false;
const IDLE_STOP_MS = 3000;
const SILENT_AHEAD = 2;
/// Silent for this long, a program has paused rather than being between
/// two writes.
const PAUSE_MS = 25;
var stream: u32 = 0;
var present = false;
var started = false;
var lock: spinlock.SpinLock = .{};

pub const WriteError = error{ NoDevice, WouldBlock };

fn word(at: usize, value: u32) void {
    @as(*align(1) volatile u32, @ptrCast(command_memory.bytes + at)).* = value;
}

/// One control request of `len` bytes already written at offset 0; the
/// reply (`reply_len` bytes) lands at 2048. True if the device said OK.
fn request(len: u32, reply_len: u32) bool {
    word(2048, 0);
    _ = control.submit(&.{
        .{ .phys = command_memory.phys, .len = len, .device_writes = false },
        .{ .phys = command_memory.phys + 2048, .len = reply_len, .device_writes = true },
    }) orelse return false;
    dev.notify(0);
    var spins: u64 = 0;
    while (control.poll() == null) : (spins += 1) {
        if (spins > 500_000_000) return false;
        @import("../../arch/arch.zig").io.pause();
    }
    dev.acknowledge();
    return @as(*align(1) volatile u32, @ptrCast(command_memory.bytes + 2048)).* == S_OK;
}

fn simple(code: u32) bool {
    word(0, code);
    word(4, stream);
    return request(8, 4);
}

fn fail(comptime why: []const u8) bool {
    console.warn("sound: virtio-sound: " ++ why, .{});
    return false;
}

pub fn init(device: mmio.Device) bool {
    if (present) return false;
    dev = device;
    _ = dev.begin(0) catch return false;
    control = dev.queue(0, 16) catch return false;
    tx = dev.queue(2, SLOTS * DESCRIPTORS) catch return false;
    command_memory = mmio.Dma.alloc(0) catch return false;
    slots = mmio.Dma.alloc(7) catch return false; // 512 KB >= SLOTS * SLOT_BYTES
    dev.ready();

    // Which stream plays? Ask for the first eight and take the first output.
    // Config: jacks, streams, channel maps (u32 each).
    const streams: u32 = @min(dev.config32(4), 8);
    word(0, R_PCM_INFO);
    word(4, 0);
    word(8, streams);
    word(12, 32);
    if (streams == 0 or !request(16, 4 + 32 * streams)) return fail("no stream information");
    var found = false;
    for (0..streams) |i| {
        const info = command_memory.bytes + 2048 + 4 + i * 32;
        if (info[24] == DIRECTION_OUTPUT) {
            stream = @intCast(i);
            found = true;
            break;
        }
    }
    if (!found) return fail("no output stream");

    word(0, R_PCM_SET_PARAMS);
    word(4, stream);
    word(8, MAX_QUEUED); // buffer bytes
    word(12, PERIOD); // period bytes
    word(16, 0); // features
    command_memory.bytes[20] = 2; // channels
    command_memory.bytes[21] = FMT_S16;
    command_memory.bytes[22] = RATE_48000;
    command_memory.bytes[23] = 0;
    if (!request(24, 4)) return fail("48 kHz 16-bit stereo refused");
    if (!simple(R_PCM_PREPARE)) return fail("prepare refused");
    present = true;
    console.print("[ ok ] sound: virtio-sound, stream {d}, 48 kHz 16-bit stereo\n", .{stream});
    return true;
}

pub fn isPresent() bool {
    return present;
}

fn reclaimLocked() void {
    while (tx.poll()) |done| {
        const slot = slot_of[done.id];
        slot_busy[slot] = false;
        slot_len[slot] = 0;
        slot_silent[slot] = false;
    }
    dev.acknowledge();
}

/// Bytes written but not yet played.
pub fn queuedBytes() u64 {
    if (!present) return 0;
    const state = spinlock.acquireIrqSave(&lock);
    defer spinlock.releaseIrqRestore(&lock, state);
    reclaimLocked();
    return queuedLocked();
}

fn queuedLocked() u64 {
    var total: u64 = 0;
    for (slot_len, slot_silent) |n, silent| {
        if (!silent) total += n;
    }
    return total;
}

/// Queue PCM (whole frames, at most one period per call is taken). Blocks
/// while a third of a second is queued, unless `nonblock`. Call with interrupts enabled.
pub fn writeStream(data: []const u8, nonblock: bool) WriteError!usize {
    if (!present) return WriteError.NoDevice;
    ensureService();
    var usable: usize = @min(data.len, PERIOD);
    usable -= usable % FRAME_BYTES;
    if (usable == 0) return 0;
    while (true) {
        {
            const state = spinlock.acquireIrqSave(&lock);
            defer spinlock.releaseIrqRestore(&lock, state);
            reclaimLocked();
            if (queuedLocked() + usable <= MAX_QUEUED and submitLocked(data[0..usable], false)) {
                last_write_ms = nowMs();
                return usable;
            }
        }
        if (nonblock) return WriteError.WouldBlock;
        sched.sleepMs(2);
    }
}

fn nowMs() u64 {
    return @import("../../arch/arch.zig").tsc.microsSinceBoot() / 1000;
}

/// Queue one period (`pcm`, or silence when `silent`) in a free slot.
/// False when every slot is out.
fn submitLocked(pcm: []const u8, silent: bool) bool {
    for (&slot_busy, 0..) |*busy, slot| {
        if (busy.*) continue;
        const at = slots.bytes + slot * SLOT_BYTES;
        @as(*align(1) u32, @ptrCast(at)).* = stream;
        const len: usize = if (silent) PERIOD else pcm.len;
        if (silent) @memset(at[HEADER..][0..PERIOD], 0) else @memcpy(at[HEADER..][0..len], pcm);
        const phys = slots.phys + slot * SLOT_BYTES;
        const id = tx.submit(&.{
            .{ .phys = phys, .len = @intCast(HEADER + len), .device_writes = false },
            .{ .phys = phys + STATUS_AT, .len = 8, .device_writes = true },
        }) orelse return false;
        slot_of[id] = @intCast(slot);
        busy.* = true;
        slot_len[slot] = @intCast(len);
        slot_silent[slot] = silent;
        dev.notify(2);
        // Start once the first period is queued: the device then never
        // begins with nothing to play.
        if (!started) started = simple(R_PCM_START);
        return true;
    }
    return false;
}

fn ensureService() void {
    if (@atomicRmw(bool, &service_started, .Xchg, true, .acq_rel)) return;
    _ = sched.spawn("sound", serviceThread, null, .realtime) catch {
        @atomicStore(bool, &service_started, false, .release);
    };
}

/// While a program pauses, keep silence playing; after a few idle seconds,
/// let the device run dry.
fn serviceThread(_: ?*anyopaque) void {
    while (true) {
        {
            const state = spinlock.acquireIrqSave(&lock);
            defer spinlock.releaseIrqRestore(&lock, state);
            reclaimLocked();
            var out: usize = 0;
            for (slot_busy) |busy| out += @intFromBool(busy);
            const idle = nowMs() -| last_write_ms;
            if (started and out < SILENT_AHEAD and idle >= PAUSE_MS and idle < IDLE_STOP_MS) {
                _ = submitLocked(&.{}, true);
            }
        }
        sched.sleepMs(5);
    }
}
