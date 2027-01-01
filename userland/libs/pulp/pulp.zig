//! Pulp — the Orange OS C library.
//!
//! Everything a ring 3 program needs that is not the kernel: syscall wrappers,
//! string handling, formatted output, and an allocator. Programs import this
//! instead of writing `syscall` by hand.
//!
//! There is no libc underneath. Pulp *is* the bottom.

const std = @import("std");
pub const desktop_profile = @import("ui_options").desktop_profile;
pub const runtime_test = @import("ui_options").runtime_test;
pub const wpe_probes = @import("ui_options").wpe_probes;
pub const wpe_first = @import("ui_options").wpe_first;
pub const runtime_orphan_waves = @import("ui_options").runtime_orphan_waves;

// ── Syscall numbers — must match kernel/syscall/syscall.zig ─────────────────

pub const NR = struct {
    pub const exit: u64 = 0;
    pub const write: u64 = 1;
    pub const getpid: u64 = 4;
    pub const yield: u64 = 7;
    pub const spawn: u64 = 8;
    pub const wait: u64 = 9;
    pub const mmap: u64 = 10;
    pub const munmap: u64 = 11;
    pub const mprotect: u64 = 12;
    pub const vm_reserve: u64 = 13;
    pub const vm_commit: u64 = 14;
    pub const vm_decommit: u64 = 15;
    pub const tls_set_base: u64 = 16;
    pub const tls_get_base: u64 = 17;
    pub const user_wait: u64 = 18;
    pub const user_wake: u64 = 19;
    pub const thread_create: u64 = 40;
    pub const thread_exit: u64 = 41;
    pub const gettid: u64 = 45;
    pub const sleep_ms: u64 = 61;
    pub const open: u64 = 20;
    pub const mkdir: u64 = 30;
    pub const fs_sync: u64 = 164;
    pub const clipboard: u64 = 165;
    pub const local_zone: u64 = 167;
    pub const close: u64 = 21;
    pub const read: u64 = 22;
    pub const readdir: u64 = 34;
    pub const readdir_page: u64 = 38;
    pub const port_create: u64 = 50;
    pub const port_connect: u64 = 51;
    pub const port_send: u64 = 52;
    pub const port_recv: u64 = 53;
    pub const rename: u64 = 33;
    pub const unlink: u64 = 32;
    pub const rmdir: u64 = 31;
    pub const stat: u64 = 25;
    pub const statfs: u64 = 122;
    pub const shm_create: u64 = 54;
    pub const shm_map: u64 = 55;
    pub const handle_close: u64 = 56;
    pub const shm_open: u64 = 57;
    pub const shm_size: u64 = 58;
    pub const pty_create: u64 = 80;
    pub const pty_read: u64 = 81;
    pub const pty_write: u64 = 82;
    pub const spawn_pty: u64 = 83;
    pub const net_ping: u64 = 90;
    pub const net_info: u64 = 91;
    pub const net_resolve: u64 = 92;
    pub const udp_open: u64 = 93;
    pub const udp_send: u64 = 94;
    pub const udp_recv: u64 = 95;
    pub const udp_close: u64 = 96;
    pub const tcp_connect: u64 = 97;
    pub const tcp_send: u64 = 98;
    pub const tcp_recv: u64 = 99;
    pub const tcp_close: u64 = 100;
    pub const fb_acquire: u64 = 70;
    pub const fb_map: u64 = 71;
    pub const input_read: u64 = 72;
    pub const uptime: u64 = 60;
    pub const input_bind: u64 = 73;
    pub const input_wait: u64 = 74;
    pub const fb_flush: u64 = 75;
};

pub const STDIN: u64 = 0;
pub const STDOUT: u64 = 1;
pub const STDERR: u64 = 2;

// ── Raw syscall entry ───────────────────────────────────────────────────────
// x86-64: the number in rax, arguments in rdi, rsi, rdx, r10, r8, r9. Not
// rcx: the `syscall` instruction overwrites it with the return address.
// Arm64: the number in x8, arguments in x0 to x5, `svc #0`; the result
// comes back in x0. The kernel restores every other register.

pub const is_arm = @import("builtin").cpu.arch == .aarch64;

inline fn armCall(nr: u64, a0: u64, a1: u64, a2: u64, a3: u64, a4: u64, a5: u64) i64 {
    return asm volatile ("svc #0"
        : [ret] "={x0}" (-> i64),
        : [nr] "{x8}" (nr),
          [a0] "{x0}" (a0),
          [a1] "{x1}" (a1),
          [a2] "{x2}" (a2),
          [a3] "{x3}" (a3),
          [a4] "{x4}" (a4),
          [a5] "{x5}" (a5),
        : "memory"
    );
}

pub inline fn syscall0(nr: u64) i64 {
    if (is_arm) return armCall(nr, 0, 0, 0, 0, 0, 0);
    return asm volatile ("syscall"
        : [ret] "={rax}" (-> i64),
        : [nr] "{rax}" (nr),
        : "rcx", "r11", "memory"
    );
}

pub inline fn syscall1(nr: u64, a0: u64) i64 {
    if (is_arm) return armCall(nr, a0, 0, 0, 0, 0, 0);
    return asm volatile ("syscall"
        : [ret] "={rax}" (-> i64),
        : [nr] "{rax}" (nr),
          [a0] "{rdi}" (a0),
        : "rcx", "r11", "memory"
    );
}

pub inline fn syscall2(nr: u64, a0: u64, a1: u64) i64 {
    if (is_arm) return armCall(nr, a0, a1, 0, 0, 0, 0);
    return asm volatile ("syscall"
        : [ret] "={rax}" (-> i64),
        : [nr] "{rax}" (nr),
          [a0] "{rdi}" (a0),
          [a1] "{rsi}" (a1),
        : "rcx", "r11", "memory"
    );
}

pub inline fn syscall3(nr: u64, a0: u64, a1: u64, a2: u64) i64 {
    if (is_arm) return armCall(nr, a0, a1, a2, 0, 0, 0);
    return asm volatile ("syscall"
        : [ret] "={rax}" (-> i64),
        : [nr] "{rax}" (nr),
          [a0] "{rdi}" (a0),
          [a1] "{rsi}" (a1),
          [a2] "{rdx}" (a2),
        : "rcx", "r11", "memory"
    );
}

pub inline fn syscall4(nr: u64, a0: u64, a1: u64, a2: u64, a3: u64) i64 {
    if (is_arm) return armCall(nr, a0, a1, a2, a3, 0, 0);
    return asm volatile ("syscall"
        : [ret] "={rax}" (-> i64),
        : [nr] "{rax}" (nr),
          [a0] "{rdi}" (a0),
          [a1] "{rsi}" (a1),
          [a2] "{rdx}" (a2),
          [a3] "{r10}" (a3),
        : "rcx", "r11", "memory"
    );
}

/// Which processor this code is running on, as a hint (it can change at
/// any moment). For tests that check work really spreads across processors.
pub fn processorHint() u32 {
    if (is_arm) {
        // The kernel keeps each processor's number in TPIDRRO_EL0, which
        // programs may read but not write.
        return @truncate(asm volatile ("mrs %[out], tpidrro_el0"
            : [out] "=r" (-> u64),
        ));
    }
    // CPUID leaf 1: the local APIC id in EBX bits 24 to 31.
    var ebx: u32 = undefined;
    asm volatile (
        \\ xchgq %%rbx, %%rsi
        \\ cpuid
        \\ xchgq %%rbx, %%rsi
        : [ebx] "={esi}" (ebx),
        : [leaf] "{eax}" (@as(u32, 1)),
        : "eax", "ecx", "edx"
    );
    return ebx >> 24;
}

/// The first word of the thread's TLS block (FS-relative on x86, through
/// TPIDR_EL0 on Arm).
pub fn tlsFirstWord() u64 {
    if (is_arm) {
        const base = asm volatile ("mrs %[out], tpidr_el0"
            : [out] "=r" (-> u64),
        );
        return @as(*const volatile u64, @ptrFromInt(base)).*;
    }
    return asm volatile ("movq %%fs:0, %[value]"
        : [value] "=r" (-> u64),
    );
}

// ── Errors ──────────────────────────────────────────────────────────────────

pub const Error = error{
    InvalidArgument,
    Unsupported,
    ConnectionReset,
    NotConnected,
    TimedOut,
    WouldBlock,
    ConnectionRefused,
    NotFound,
    IoError,
    BadFd,
    NoChild,
    NoMemory,
    TooManyOpen,
    IsDirectory,
    NameTooLong,
    Fault,
    Unknown,
};

fn errno(v: i64) Error {
    return switch (-v) {
        22 => Error.InvalidArgument,
        95 => Error.Unsupported,
        104 => Error.ConnectionReset,
        107 => Error.NotConnected,
        110 => Error.TimedOut,
        111 => Error.ConnectionRefused,
        11 => Error.WouldBlock,
        2 => Error.NotFound,
        5 => Error.IoError,
        9 => Error.BadFd,
        10 => Error.NoChild,
        12 => Error.NoMemory,
        14 => Error.Fault,
        21 => Error.IsDirectory,
        24 => Error.TooManyOpen,
        36 => Error.NameTooLong,
        else => Error.Unknown,
    };
}

// ── Process ─────────────────────────────────────────────────────────────────

/// End the whole program — every thread — with `code`.
pub fn exit(code: u8) noreturn {
    _ = syscall1(NR.exit, code);
    unreachable;
}

/// Tell the kernel this port is the compositor's client port, so messages to
/// it wake the same channel `waitInput` blocks on.
pub fn inputBind(port: i64) void {
    _ = syscall1(NR.input_bind, @bitCast(port));
}

/// Block until input or a client message arrives, or `timeout_ms` passes.
/// A timeout of 0 waits indefinitely.
pub fn waitInput(timeout_ms: u64) void {
    _ = syscall1(NR.input_wait, timeout_ms);
}

/// The program's id; every thread of one program sees the same value.
pub fn getpid() i64 {
    return syscall0(NR.getpid);
}

/// The calling thread's id. The first thread's id is the program's pid.
pub fn gettid() i64 {
    return syscall0(NR.gettid);
}

pub fn yield() void {
    _ = syscall0(NR.yield);
}

pub const calendar = @import("calendar");
/// Minutes local time is ahead of UTC: the computer's own zone when its
/// companion or launcher gave it, otherwise the one this was built with.
pub fn timezoneMinutes() i32 {
    const value = syscall4(NR.local_zone, 0, 0, 0, 0);
    return if (value < 0) @import("ui_options").timezone_minutes else @intCast(value - 1440);
}
/// The zone's name ("Europe/Berlin"), when known.
pub fn timezoneName(out: *[48]u8) ?[]const u8 {
    const n = syscall4(NR.local_zone, 1, @intFromPtr(out), out.len, 0);
    return if (n <= 0) null else out[0..@intCast(n)];
}
/// Only the host companion's agent may.
pub fn timezoneSet(minutes: i32, name: []const u8) bool {
    return syscall4(NR.local_zone, 2, @intFromPtr(name.ptr), name.len, @intCast(minutes + 1440)) == 0;
}
pub fn wallTime() ?u64 {
    const value = syscall0(62);
    return if (value < 0) null else @intCast(value);
}

pub fn uptimeMs() u64 {
    const v = syscall0(NR.uptime);
    return if (v < 0) 0 else @intCast(v);
}

/// Start a program and return its pid.
pub fn spawn(path: []const u8) Error!i64 {
    const r = syscall2(NR.spawn, @intFromPtr(path.ptr), path.len);
    if (r < 0) return errno(r);
    return r;
}

/// Wait for a pid, returning its exit code. Blocks.
pub fn wait(pid: i64) Error!i64 {
    const r = syscall2(NR.wait, @bitCast(pid), 0);
    if (r < 0) return errno(r);
    return r;
}

/// Non-blocking wait. Returns null if the process is still running.
///
/// A supervisor with several services must use this: blocking on each in turn
/// means one long-running service stops it noticing that any other has died.
pub fn waitNoHang(pid: i64) Error!?i64 {
    const r = syscall2(NR.wait, @bitCast(pid), 1);
    if (r == -11) return null; // EAGAIN: still running
    if (r < 0) return errno(r);
    return r;
}

pub fn sleepMs(ms: u64) void {
    _ = syscall1(NR.sleep_ms, ms);
}

// ── I/O ─────────────────────────────────────────────────────────────────────

pub fn write(fd: u64, bytes: []const u8) Error!usize {
    const r = syscall3(NR.write, fd, @intFromPtr(bytes.ptr), bytes.len);
    if (r < 0) return errno(r);
    return @intCast(r);
}

pub fn read(fd: u64, buf: []u8) Error!usize {
    const r = syscall3(NR.read, fd, @intFromPtr(buf.ptr), buf.len);
    if (r < 0) return errno(r);
    return @intCast(r);
}

pub fn open(path: []const u8) Error!i64 {
    const r = syscall3(NR.open, @intFromPtr(path.ptr), path.len, 0);
    if (r < 0) return errno(r);
    return r;
}

/// Flags for `openWith`, as the kernel's VFS defines them.
pub const OPEN_READ: u64 = 1;
pub const OPEN_WRITE: u64 = 2;
pub const OPEN_CREATE: u64 = 4;
pub const OPEN_TRUNCATE: u64 = 16;

pub fn openWith(path: []const u8, flags: u64) Error!i64 {
    const r = syscall3(NR.open, @intFromPtr(path.ptr), path.len, flags);
    if (r < 0) return errno(r);
    return r;
}

/// Create a directory; an existing one is not an error.
pub fn mkdir(path: []const u8) Error!void {
    const r = syscall2(NR.mkdir, @intFromPtr(path.ptr), path.len);
    if (r < 0 and r != -17) return errno(r);
}

/// Fill `buf` with random bytes from the kernel.
pub fn random(buf: []u8) Error!void {
    var done: usize = 0;
    while (done < buf.len) {
        const r = syscall3(148, @intFromPtr(buf.ptr) + done, buf.len - done, 0);
        if (r <= 0) return errno(if (r == 0) -5 else r);
        done += @intCast(r);
    }
}

/// Move or rename a file or directory within one filesystem.
pub fn rename(from: []const u8, to: []const u8) Error!void {
    const r = syscall4(NR.rename, @intFromPtr(from.ptr), from.len, @intFromPtr(to.ptr), to.len);
    if (r < 0) return errno(r);
}

/// Delete a file.
pub fn unlink(path: []const u8) Error!void {
    const r = syscall2(NR.unlink, @intFromPtr(path.ptr), path.len);
    if (r < 0) return errno(r);
}

/// Delete an empty directory.
pub fn rmdir(path: []const u8) Error!void {
    const r = syscall2(NR.rmdir, @intFromPtr(path.ptr), path.len);
    if (r < 0) return errno(r);
}

/// What `stat` reports: size in bytes, kind (1 file, 2 directory), and
/// whether the file's filesystem can be written (mode bit 2).
pub const FileStatus = extern struct {
    size: u64,
    kind: u32,
    mode: u32 = 0,
    /// Together these name the file, whatever path led to it.
    inode: u64 = 0,
    device: u32 = 0,
    reserved: u32 = 0,

    pub fn isDir(self: FileStatus) bool {
        return self.kind == 2;
    }
    pub fn writable(self: FileStatus) bool {
        return self.mode & 2 != 0;
    }
};

pub fn stat(path: []const u8) Error!FileStatus {
    var out: FileStatus = undefined;
    const r = syscall3(NR.stat, @intFromPtr(path.ptr), path.len, @intFromPtr(&out));
    if (r < 0) return errno(r);
    return out;
}

/// True when `path` exists.
pub fn exists(path: []const u8) bool {
    _ = stat(path) catch return false;
    return true;
}

/// Space on the filesystem holding `path`.
pub const FsStatus = extern struct { total_bytes: u64, free_bytes: u64, read_only: u32, reserved: u32 = 0 };
pub fn statfs(path: []const u8) Error!FsStatus {
    var out: FsStatus = undefined;
    const r = syscall3(NR.statfs, @intFromPtr(path.ptr), path.len, @intFromPtr(&out));
    if (r < 0) return errno(r);
    return out;
}

/// Make what was written to `fd` durable (the /data volume saves to disk;
/// memory and read-only files have nothing to save).
pub fn fsSync(fd: i64) Error!void {
    const r = syscall1(NR.fs_sync, @bitCast(fd));
    if (r < 0) return errno(r);
}

/// The most text the clipboard holds.
pub const CLIPBOARD_MAX = 256 * 1024;
pub const Clipboard = struct { serial: u32, len: usize };

/// The clipboard's change counter and length, without reading it.
pub fn clipboardState() Clipboard {
    const r: u64 = @bitCast(syscall1(NR.clipboard, 0));
    return .{ .serial = @truncate(r >> 32), .len = @as(u32, @truncate(r)) };
}

/// Copy the clipboard's text, from `offset` on, into `out`.
pub fn clipboardRead(offset: usize, out: []u8) []const u8 {
    const r = syscall4(NR.clipboard, 1, @intFromPtr(out.ptr), out.len, offset);
    return if (r < 0) out[0..0] else out[0..@intCast(r)];
}

/// Replace the clipboard's text for every program. False when it is too long.
pub fn clipboardSet(text: []const u8) bool {
    return syscall3(NR.clipboard, 2, @intFromPtr(text.ptr), text.len) >= 0;
}

pub fn close(fd: i64) void {
    _ = syscall1(NR.close, @bitCast(fd));
}

/// One directory entry, as the kernel hands it back.
pub const DirEntry = extern struct {
    inode: u32,
    type: u8,
    name_len: u8,
    name: [128]u8,

    pub fn nameSlice(self: *const DirEntry) []const u8 {
        return self.name[0..self.name_len];
    }
    pub fn isDir(self: *const DirEntry) bool {
        return self.type == 2;
    }
};

/// Read up to `out.len` entries from a directory. Returns how many.
pub fn readdir(path: []const u8, out: []DirEntry) Error!usize {
    const r = syscall4(
        NR.readdir,
        @intFromPtr(path.ptr),
        path.len,
        @intFromPtr(out.ptr),
        out.len,
    );
    if (r < 0) return errno(r);
    return @intCast(r);
}

/// Read at most 32 entries after `skip` representable entries. Zero means EOF.
/// Ordinals are stable on the current immutable CitrusFS mount, not a snapshot
/// contract for a future writable filesystem. Legacy readdir remains unchanged.
pub fn readdirPage(path: []const u8, out: []DirEntry, skip: usize) Error!usize {
    const r = syscall6(NR.readdir_page, @intFromPtr(path.ptr), path.len, @intFromPtr(out.ptr), out.len, skip, 0);
    if (r < 0) return errno(r);
    return @intCast(r);
}

// ── IPC ─────────────────────────────────────────────────────────────────────
//
// Handles are capabilities: opaque integers, valid only in the process holding
// them, with nothing to guess or forge. A process starts with none.

pub const MAX_PAYLOAD: usize = 4096;

/// Create a named port. Returns a handle.
pub fn portCreate(name: []const u8) Error!i64 {
    const r = syscall2(NR.port_create, @intFromPtr(name.ptr), name.len);
    if (r < 0) return errno(r);
    return r;
}

/// Obtain a handle to an existing port.
pub fn portConnect(name: []const u8) Error!i64 {
    const r = syscall2(NR.port_connect, @intFromPtr(name.ptr), name.len);
    if (r < 0) return errno(r);
    return r;
}

/// Queue a message. Returns its sequence number.
pub fn portSend(h: i64, opcode: u32, payload: []const u8) Error!u64 {
    const r = syscall4(
        NR.port_send,
        @bitCast(h),
        opcode,
        @intFromPtr(payload.ptr),
        payload.len,
    );
    if (r < 0) return errno(r);
    return @intCast(r);
}

pub const Received = struct {
    opcode: u32,
    len: usize,
};

/// Receive a message with its opcode. Blocks by default.
pub fn portRecvMsg(h: i64, buf: []u8, blocking: bool) Error!Received {
    const r = syscall4(
        NR.port_recv,
        @bitCast(h),
        @intFromPtr(buf.ptr),
        buf.len,
        if (blocking) 1 else 0,
    );
    if (r < 0) return errno(r);
    const v: u64 = @bitCast(r);
    return .{ .opcode = @truncate(v >> 32), .len = @intCast(v & 0xFFFF_FFFF) };
}

/// Receive, discarding the opcode.
pub fn portRecv(h: i64, buf: []u8, blocking: bool) Error!usize {
    const r = try portRecvMsg(h, buf, blocking);
    return r.len;
}

/// Allocate a named shared buffer. An empty name makes it private.
pub fn shmCreate(name: []const u8, size: usize) Error!i64 {
    const r = syscall3(NR.shm_create, @intFromPtr(name.ptr), name.len, size);
    if (r < 0) return errno(r);
    return r;
}

/// Get a handle to a shared buffer someone else created.
pub fn shmOpen(name: []const u8) Error!i64 {
    const r = syscall2(NR.shm_open, @intFromPtr(name.ptr), name.len);
    if (r < 0) return errno(r);
    return r;
}

/// Bytes in a shared buffer (page-rounded).
pub fn shmSize(h: i64) Error!usize {
    const r = syscall1(NR.shm_size, @bitCast(h));
    if (r < 0) return errno(r);
    return @intCast(r);
}

/// Map shared memory into this process. Returns the address.
pub fn shmMap(h: i64, writable: bool) Error![*]u8 {
    const r = syscall2(NR.shm_map, @bitCast(h), if (writable) 1 else 0);
    if (r < 0) return errno(r);
    return @ptrFromInt(@as(u64, @bitCast(r)));
}

pub fn handleClose(h: i64) void {
    _ = syscall1(NR.handle_close, @bitCast(h));
}

// ── Display and input ───────────────────────────────────────────────────────

pub const FbInfo = extern struct {
    width: u32,
    height: u32,
    pitch: u32,
    bpp: u32,
    red_shift: u8,
    green_shift: u8,
    blue_shift: u8,
    reserved: u8,
};

pub const EV_KEY: u8 = 1;
pub const EV_MOUSE: u8 = 2;
/// The mouse wheel turned: `dy` steps, positive towards the user.
pub const EV_WHEEL: u8 = 3;

pub const InputEvent = extern struct {
    kind: u8,
    /// key: scancode. mouse: button bitmask (1 left, 2 right, 4 middle).
    code: u8,
    /// key: bit 0 pressed, bit 1 extended.
    value: u8,
    reserved: u8,
    dx: i32,
    dy: i32,

    pub fn isPress(self: *const InputEvent) bool {
        return self.value & 1 != 0;
    }
};

/// Claim the screen. Only one process may hold it.
pub fn fbAcquire() Error!FbInfo {
    var info: FbInfo = undefined;
    const r = syscall1(NR.fb_acquire, @intFromPtr(&info));
    if (r < 0) return errno(r);
    return info;
}

/// Show what was drawn in a rectangle of screen pixels. Needed when
/// FbInfo.reserved has bit 0 set (a virtual GPU); a no-op otherwise.
pub fn fbFlush(x: u32, y: u32, w: u32, h: u32) void {
    _ = syscall4(NR.fb_flush, x, y, w, h);
}

/// Map the framebuffer. Requires fbAcquire first.
pub fn fbMap() Error![*]u32 {
    const r = syscall0(NR.fb_map);
    if (r < 0) return errno(r);
    return @ptrFromInt(@as(u64, @bitCast(r)));
}

/// Drain pending input events. Returns how many were read.
pub fn inputRead(out: []InputEvent) usize {
    const r = syscall2(NR.input_read, @intFromPtr(out.ptr), out.len);
    if (r < 0) return 0;
    return @intCast(r);
}

// ── Pseudo-terminals ────────────────────────────────────────────────────────

/// Create a PTY. Returns the master handle; the slave is bound to whatever
/// spawnPty starts.
pub fn ptyCreate() Error!i64 {
    const r = syscall0(NR.pty_create);
    if (r < 0) return errno(r);
    return r;
}

/// Read what the program on the slave end has written. Non-blocking.
pub fn ptyRead(h: i64, buf: []u8) usize {
    const r = syscall3(NR.pty_read, @bitCast(h), @intFromPtr(buf.ptr), buf.len);
    if (r < 0) return 0;
    return @intCast(r);
}

/// Supply input the program on the slave end will read from stdin.
pub fn ptyWrite(h: i64, bytes: []const u8) usize {
    const r = syscall3(NR.pty_write, @bitCast(h), @intFromPtr(bytes.ptr), bytes.len);
    if (r < 0) return 0;
    return @intCast(r);
}

/// Start a program with its stdio bound to a PTY.
pub fn spawnPty(path: []const u8, h: i64) Error!i64 {
    const r = syscall3(NR.spawn_pty, @intFromPtr(path.ptr), path.len, @bitCast(h));
    if (r < 0) return errno(r);
    return r;
}

// ── Networking ──────────────────────────────────────────────────────────────

pub const NetInfo = extern struct {
    ip: u32,
    gateway: u32,
    netmask: u32,
    up: u32,
    mac: [6]u8,
    reserved: [2]u8,
};

pub fn netInfo() Error!NetInfo {
    var info: NetInfo = undefined;
    const r = syscall1(NR.net_info, @intFromPtr(&info));
    if (r < 0) return errno(r);
    return info;
}

/// One ICMP echo request. Returns the round trip in microseconds, or null if
/// nothing came back.
pub fn ping(ip: [4]u8, seq: u16, timeout_ms: u64) ?u64 {
    const packed_ip: u64 = @as(u64, ip[0]) | (@as(u64, ip[1]) << 8) |
        (@as(u64, ip[2]) << 16) | (@as(u64, ip[3]) << 24);
    const r = syscall3(NR.net_ping, packed_ip, seq, timeout_ms);
    if (r < 0) return null;
    return @intCast(r);
}

/// Resolve a hostname to an IPv4 address.
pub fn resolve(name: []const u8) ?[4]u8 {
    const r = syscall2(NR.net_resolve, @intFromPtr(name.ptr), name.len);
    if (r < 0) return null;
    return unpackIp(@truncate(@as(u64, @bitCast(r))));
}

pub fn udpOpen(port: u16) Error!i64 {
    const r = syscall1(NR.udp_open, port);
    if (r < 0) return errno(r);
    return r;
}

pub fn udpSend(sock: i64, dst: [4]u8, port: u16, data: []const u8) Error!usize {
    const ip: u64 = @as(u64, dst[0]) | (@as(u64, dst[1]) << 8) |
        (@as(u64, dst[2]) << 16) | (@as(u64, dst[3]) << 24);
    // Pointer and length share one argument: the syscall ABI is out of
    // registers at this arity.
    const packed_buf = @intFromPtr(data.ptr) | (data.len << 48);
    const r = syscall4(NR.udp_send, @bitCast(sock), ip, port, packed_buf);
    if (r < 0) return errno(r);
    return @intCast(r);
}

pub fn udpRecv(sock: i64, buf: []u8) ?usize {
    const r = syscall3(NR.udp_recv, @bitCast(sock), @intFromPtr(buf.ptr), buf.len);
    if (r < 0) return null;
    return @intCast(r);
}

pub fn udpClose(sock: i64) void {
    _ = syscall1(NR.udp_close, @bitCast(sock));
}

/// Open a TCP connection. Blocks until the handshake completes.
pub fn tcpConnect(ip: [4]u8, port: u16, timeout_ms: u64) Error!i64 {
    const packed_ip: u64 = @as(u64, ip[0]) | (@as(u64, ip[1]) << 8) |
        (@as(u64, ip[2]) << 16) | (@as(u64, ip[3]) << 24);
    const r = syscall3(NR.tcp_connect, packed_ip, port, timeout_ms);
    if (r < 0) return errno(r);
    return r;
}

pub fn tcpSend(sock: i64, data: []const u8) Error!usize {
    const r = syscall3(NR.tcp_send, @bitCast(sock), @intFromPtr(data.ptr), data.len);
    if (r < 0) return errno(r);
    return @intCast(r);
}

/// Read from a connection. Returns 0 at end of stream or on timeout.
pub fn tcpRecv(sock: i64, buf: []u8, timeout_ms: u64) Error!usize {
    const r = syscall4(NR.tcp_recv, @bitCast(sock), @intFromPtr(buf.ptr), buf.len, timeout_ms);
    if (r < 0) return errno(r);
    return @intCast(r);
}

pub fn tcpClose(sock: i64) void {
    _ = syscall1(NR.tcp_close, @bitCast(sock));
}

pub fn unpackIp(v: u32) [4]u8 {
    return .{
        @truncate(v),
        @truncate(v >> 8),
        @truncate(v >> 16),
        @truncate(v >> 24),
    };
}

// ── Convenience output ──────────────────────────────────────────────────────

pub fn puts(s: []const u8) void {
    _ = write(STDOUT, s) catch {};
}

pub fn eputs(s: []const u8) void {
    _ = write(STDERR, s) catch {};
}

/// Formatted output. The 1 KiB line buffer is deliberate: a userland program
/// that needs more than that per call should be writing in chunks.
pub fn print(comptime fmt: []const u8, args: anytype) void {
    var buf: [1024]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, fmt, args) catch {
        puts("<format error>\n");
        return;
    };
    puts(s);
}

// ── Owned virtual memory ────────────────────────────────────────────────────
pub inline fn syscall6(nr: u64, a0: u64, a1: u64, a2: u64, a3: u64, a4: u64, a5: u64) i64 {
    if (is_arm) return armCall(nr, a0, a1, a2, a3, a4, a5);
    return asm volatile ("syscall"
        : [ret] "={rax}" (-> i64),
        : [nr] "{rax}" (nr),
          [a0] "{rdi}" (a0),
          [a1] "{rsi}" (a1),
          [a2] "{rdx}" (a2),
          [a3] "{r10}" (a3),
          [a4] "{r8}" (a4),
          [a5] "{r9}" (a5),
        : "rcx", "r11", "memory"
    );
}
/// Writable and executable at once is refused (W^X): write code under
/// `read_write`, then switch the pages to `read_execute` before running them.
pub const MemoryProtection = enum(u64) { none = 0, read = 1, read_write = 3, read_execute = 5 };
/// Allocate zeroed anonymous memory. Length is rounded up to a page. Each
/// allocation is independently releasable.
pub fn mapMemory(length: usize, protection: MemoryProtection) Error![]align(4096) u8 {
    const result = syscall6(NR.mmap, 0, length, @intFromEnum(protection), 0x22, std.math.maxInt(u64), 0);
    if (result < 0) return errno(result);
    const pointer: [*]align(4096) u8 = @ptrFromInt(@as(u64, @intCast(result)));
    return pointer[0..std.mem.alignForward(usize, length, 4096)];
}
/// Release a page-aligned subrange of an owned anonymous mapping. A middle
/// removal leaves two live regions; unmap each survivor separately.
pub fn unmapMemory(memory: []align(4096) u8) Error!void {
    const result = syscall2(NR.munmap, @intFromPtr(memory.ptr), memory.len);
    if (result < 0) return errno(result);
}
pub fn protectMemory(memory: []align(4096) u8, protection: MemoryProtection) Error!void {
    const result = syscall3(NR.mprotect, @intFromPtr(memory.ptr), memory.len, @intFromEnum(protection));
    if (result < 0) return errno(result);
}

/// Virtual address space without physical pages. Access it only after commit.
pub const MemoryReservation = struct { address: u64, len: usize };

pub fn reserveMemory(length: usize) Error!MemoryReservation {
    const result = syscall1(NR.vm_reserve, length);
    if (result < 0) return errno(result);
    return .{ .address = @intCast(result), .len = std.mem.alignForward(usize, length, 4096) };
}

fn reservationRange(reservation: MemoryReservation, offset: usize, length: usize) Error!u64 {
    if (length == 0 or offset % 4096 != 0 or length % 4096 != 0 or
        offset > reservation.len or length > reservation.len - offset) return Error.InvalidArgument;
    return std.math.add(u64, reservation.address, offset) catch Error.InvalidArgument;
}

/// Commit zeroed pages within one reservation, at most 64 MiB per call.
pub fn commitMemory(reservation: MemoryReservation, offset: usize, length: usize, protection: MemoryProtection) Error![]align(4096) u8 {
    const address = try reservationRange(reservation, offset, length);
    const result = syscall3(NR.vm_commit, address, length, @intFromEnum(protection));
    if (result < 0) return errno(result);
    const pointer: [*]align(4096) u8 = @ptrFromInt(address);
    return pointer[0..length];
}

/// Drop resident pages; a later commit of the same range starts zeroed.
pub fn decommitMemory(reservation: MemoryReservation, offset: usize, length: usize) Error!void {
    const address = try reservationRange(reservation, offset, length);
    const result = syscall2(NR.vm_decommit, address, length);
    if (result < 0) return errno(result);
}

pub fn releaseReservedMemory(reservation: MemoryReservation) Error!void {
    const result = syscall2(NR.munmap, reservation.address, reservation.len);
    if (result < 0) return errno(result);
}

/// Store the user-space thread pointer used by x86-64 FS-relative TLS loads.
/// The process owns the pointed-to memory; it is not copied by the kernel.
pub fn setTlsBase(base: u64) Error!void {
    const result = syscall1(NR.tls_set_base, base);
    if (result < 0) return errno(result);
}

pub fn getTlsBase() u64 {
    const result = syscall0(NR.tls_get_base);
    return if (result < 0) 0 else @intCast(result);
}

/// Wait while a shared or private aligned word equals `expected`. Callers
/// must always recheck their condition after waking; wakes may be spurious.
/// A zero timeout waits without a deadline.
pub fn waitWord(word: *const u32, expected: u32, timeout_ms: u64) Error!void {
    const result = syscall3(NR.user_wait, @intFromPtr(word), expected, timeout_ms);
    if (result < 0) return errno(result);
}

pub fn wakeWord(word: *const u32, count: u32) Error!usize {
    const result = syscall2(NR.user_wake, @intFromPtr(word), count);
    if (result < 0) return errno(result);
    return @intCast(result);
}

// ── Threads ─────────────────────────────────────────────────────────────────

/// End only the calling thread. When the last thread of a program ends this
/// way, the program exits with its code.
pub fn threadExit(code: u8) noreturn {
    _ = syscall1(NR.thread_exit, code);
    unreachable;
}

/// A thread of the calling program, running on a private stack mapping.
pub const Thread = struct {
    tid: i64,
    stack: []align(4096) u8,
    control: *Control,

    /// Lives at the top of the thread's own stack mapping.
    const Control = struct {
        /// Nonzero while the thread runs. The kernel stores 0 and wakes it
        /// once the thread will never touch its stack again.
        exit_word: u32 = 1,
        entry: *const fn (*anyopaque) void,
        context: *anyopaque,
    };

    pub const default_stack_size: usize = 256 * 1024;

    /// Run `entry(context)` on a new thread with a `stack_size`-byte stack and
    /// FS base `tls` (0 for none). `context` must outlive the thread; join it.
    pub fn spawn(entry: *const fn (*anyopaque) void, context: *anyopaque, stack_size: usize, tls: u64) Error!Thread {
        const stack = try mapMemory(stack_size, .read_write);
        errdefer unmapMemory(stack) catch {};
        const top = @intFromPtr(stack.ptr) + stack.len;
        const control_address = std.mem.alignBackward(usize, top - @sizeOf(Control), 16);
        const control: *Control = @ptrFromInt(control_address);
        control.* = .{ .entry = entry, .context = context };
        // SysV entry state: rsp % 16 == 8, as if `call` had pushed a return
        // address. Zero ends backtraces, and faults if the entry returns.
        const rsp = control_address - 8;
        @as(*u64, @ptrFromInt(rsp)).* = 0;
        const result = syscall6(NR.thread_create, @intFromPtr(&threadStart), rsp, control_address, tls, @intFromPtr(&control.exit_word), 0);
        if (result < 0) return errno(result);
        return .{ .tid = result, .stack = stack, .control = control };
    }

    /// Wait until the thread has exited, then release its stack.
    pub fn join(self: Thread) void {
        while (true) {
            const word = @atomicLoad(u32, &self.control.exit_word, .acquire);
            if (word == 0) break;
            waitWord(&self.control.exit_word, word, 0) catch {};
        }
        unmapMemory(self.stack) catch {};
    }
};

fn threadStart(control_address: u64) callconv(.c) noreturn {
    const control: *const Thread.Control = @ptrFromInt(control_address);
    control.entry(control.context);
    threadExit(0);
}

/// A mutex for threads of one program, or processes sharing the memory it is
/// in. Blocks in the kernel only when contended. Not recursive.
pub const Mutex = struct {
    /// 0 unlocked, 1 locked, 2 locked with possible waiters.
    state: u32 = 0,

    pub fn lock(self: *Mutex) void {
        if (@cmpxchgStrong(u32, &self.state, 0, 1, .acquire, .monotonic) == null) return;
        while (@atomicRmw(u32, &self.state, .Xchg, 2, .acquire) != 0) {
            waitWord(&self.state, 2, 0) catch {};
        }
    }

    pub fn unlock(self: *Mutex) void {
        if (@atomicRmw(u32, &self.state, .Xchg, 0, .release) == 2) {
            _ = wakeWord(&self.state, 1) catch 0;
        }
    }
};

// ── Legacy scratch arena ────────────────────────────────────────────────────
// Retained for existing small callers. Runtime ports should use mapMemory
// and release their owned mappings; resetting this arena is still bulk-only.

const ARENA_SIZE = 256 * 1024;
var arena: [ARENA_SIZE]u8 align(16) = undefined;
var arena_used: usize = 0;

pub fn alloc(n: usize) Error![]u8 {
    const aligned = (arena_used + 15) & ~@as(usize, 15);
    if (aligned + n > ARENA_SIZE) return Error.NoMemory;
    arena_used = aligned + n;
    return arena[aligned .. aligned + n];
}

pub fn resetArena() void {
    arena_used = 0;
}

pub fn arenaUsed() usize {
    return arena_used;
}

// ── Line input ──────────────────────────────────────────────────────────────

/// Read one line from stdin with echo and backspace handling.
/// Returns the line without its terminator, or null on EOF.
pub fn readLine(buf: []u8) ?[]const u8 {
    var len: usize = 0;
    var ch: [1]u8 = undefined;

    while (true) {
        const n = read(STDIN, &ch) catch return null;
        if (n == 0) continue;
        const c = ch[0];

        switch (c) {
            '\r', '\n' => {
                puts("\n");
                return buf[0..len];
            },
            // Backspace and DEL both arrive depending on the terminal.
            0x08, 0x7F => {
                if (len > 0) {
                    len -= 1;
                    // Erase visually: back up, overwrite with a space, back up.
                    puts("\x08 \x08");
                }
            },
            // Ctrl-C: abandon the line.
            0x03 => {
                puts("^C\n");
                return buf[0..0];
            },
            else => {
                if (c >= 0x20 and c < 0x7F and len < buf.len) {
                    buf[len] = c;
                    len += 1;
                    _ = write(STDOUT, ch[0..1]) catch {};
                }
            },
        }
    }
}

// ── String helpers ──────────────────────────────────────────────────────────

pub fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

pub fn startsWith(haystack: []const u8, needle: []const u8) bool {
    return std.mem.startsWith(u8, haystack, needle);
}

/// Split on spaces, writing slices into `out`. Returns the token count.
pub fn tokenize(line: []const u8, out: [][]const u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < line.len and n < out.len) {
        while (i < line.len and line[i] == ' ') i += 1;
        if (i >= line.len) break;
        const start = i;
        while (i < line.len and line[i] != ' ') i += 1;
        out[n] = line[start..i];
        n += 1;
    }
    return n;
}
