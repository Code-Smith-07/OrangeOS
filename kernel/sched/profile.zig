//! Where the processors spend their time: built with -Dcpu-profile, every
//! timer tick (1000 a second on each processor) notes what it interrupted.
//!
//! Nothing is printed: tools/video_perf.py reads the samples out of the
//! virtual machine's memory and names the functions, so measuring costs the
//! system almost nothing. Without the option this is empty.

const build_options = @import("build_options");
const sched = @import("sched.zig");

pub const enabled = build_options.cpu_profile;

const Sample = extern struct {
    pc: u64,
    /// The link register: who called, when the function itself makes no calls.
    lr: u64,
    /// The program's name, cut to fit.
    name: [15]u8,
    cpu: u8,
};
const COUNT = if (enabled) 1 << 17 else 1; // half a minute of four processors

export var cpu_profile_samples: [COUNT]Sample linksection(".bss") = undefined;
/// How many were ever taken; the newest is at (this - 1) mod COUNT.
export var cpu_profile_taken: u64 = 0;

pub fn sample(pc: u64, lr: u64, cpu: usize) void {
    if (!enabled) return;
    const at = @atomicRmw(u64, &cpu_profile_taken, .Add, 1, .monotonic) % COUNT;
    const s = &cpu_profile_samples[at];
    s.* = .{ .pc = pc, .lr = lr, .name = [_]u8{0} ** 15, .cpu = @truncate(cpu) };
    if (sched.currentTask()) |t| {
        const name = t.nameSlice();
        const n = @min(name.len, s.name.len);
        @memcpy(s.name[0..n], name[0..n]);
    }
}

// ── What every waiting thread waits in ──────────────────────────────────────
// For a program that has stopped answering: once a second, each program
// thread's place in its code and its callers (Arm keeps them in a chain of
// frame records). tools/video_perf.py --threads prints them.

const Thread = extern struct {
    tid: u32,
    pid: u32,
    /// task.State: 0 ready, 1 running, 2 blocked.
    state: u32,
    depth: u32,
    name: [16]u8,
    channel: u64,
    /// The system call it is in, or was last in, and its first arguments.
    call: u64,
    arguments: [3]u64,
    /// Where it is, then who called, outermost last.
    places: [28]u64,
};
const THREADS = if (enabled) 256 else 1;
export var cpu_profile_threads: [THREADS]Thread linksection(".bss") = undefined;
export var cpu_profile_thread_count: u64 = 0;

pub fn snapshot() void {
    if (!enabled) return;
    const std = @import("std");
    const arch = @import("../arch/arch.zig");
    const vmm = @import("../mm/vmm.zig");
    const pmm = @import("../mm/pmm.zig");
    var count: usize = 0;
    for (0..sched.MAX_TASKS) |i| {
        const t = sched.taskAt(i) orelse continue;
        const space = t.user_space orelse continue;
        if (count == THREADS or t.state == .zombie) continue;
        const frame: *const arch.isr.TrapFrame = @ptrFromInt(t.kstack_base + t.kstack_size - @sizeOf(arch.isr.TrapFrame));
        const out = &cpu_profile_threads[count];
        out.* = std.mem.zeroes(Thread);
        out.tid = t.tid;
        out.pid = t.ownerId();
        out.state = @intFromEnum(t.state);
        out.channel = t.wait_channel;
        const name = t.nameSlice();
        const n = @min(name.len, out.name.len);
        @memcpy(out.name[0..n], name[0..n]);
        out.call = frame.x[8];
        for (&out.arguments, 0..) |*a, k| a.* = frame.x[k];
        out.places[0] = frame.pc;
        out.places[1] = frame.x[30];
        out.depth = 2;
        var record = frame.x[29];
        while (out.depth < out.places.len and record != 0 and record % 8 == 0) {
            const physical = vmm.translate(space.pml4, record) orelse break;
            if (record % 4096 > 4096 - 16) break;
            const words: *const [2]u64 = @ptrFromInt(pmm.physToVirt(physical));
            if (words[1] == 0 or words[0] <= record) break;
            out.places[out.depth] = words[1];
            out.depth += 1;
            record = words[0];
        }
        count += 1;
    }
    @atomicStore(u64, &cpu_profile_thread_count, count, .release);
    snapshotConnections();
}

/// Every TCP connection: what arrived and was not read, what was written
/// and not acknowledged.
const Connection = extern struct { local: u16, remote: u16, state: u32, address: [4]u8, unread: u32, unsent: u32, attached: u32, received: u32, advertised: u32 };
const CONNECTIONS = if (enabled) 128 else 1;
export var cpu_profile_connections: [CONNECTIONS]Connection linksection(".bss") = undefined;
export var cpu_profile_connection_count: u64 = 0;

fn snapshotConnections() void {
    var count: usize = 0;
    var next = @import("../net/tcp.zig").firstForProfile();
    while (next) |c| : (next = c.next) {
        if (count == CONNECTIONS) break;
        cpu_profile_connections[count] = .{
            .local = c.local_port,
            .remote = c.remote_port,
            .state = @intFromEnum(c.state),
            .address = c.remote_ip,
            .unread = @intCast(c.rx_len),
            .unsent = @intCast(c.tx_len),
            .attached = @intFromBool(c.attached),
            .received = c.rcv_nxt,
            .advertised = @intCast(c.advertised),
        };
        count += 1;
    }
    @atomicStore(u64, &cpu_profile_connection_count, count, .release);
}
