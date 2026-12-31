//! Seed — PID 1.
//!
//! Reads /etc/seed.conf, starts services in the order listed, then supervises
//! them: a service that exits is restarted, with a cap so a service that
//! crashes immediately on every start does not spin forever.
//!
//! Config format, one service per line:
//!
//!     <name> <path> <policy>
//!
//! where policy is `respawn` (restart forever), `once` (start and forget), or
//! `essential` (restart, and treat repeated failure as fatal).

const std = @import("std");
const pulp = @import("pulp");

const CONF = "/etc/seed.conf";
const MAX_SERVICES = 8;
const MAX_RESTARTS = 5;

const Policy = enum { once, respawn, essential };

const Service = struct {
    name: [32]u8 = undefined,
    name_len: usize = 0,
    path: [64]u8 = undefined,
    path_len: usize = 0,
    policy: Policy = .once,
    pid: i64 = -1,
    restarts: u32 = 0,
    dead: bool = false,

    fn nameSlice(self: *const Service) []const u8 {
        return self.name[0..self.name_len];
    }
    fn pathSlice(self: *const Service) []const u8 {
        return self.path[0..self.path_len];
    }
};

var services: [MAX_SERVICES]Service = undefined;
var service_count: usize = 0;

fn banner() void {
    pulp.puts("\n");
    pulp.puts("  \x1b[38;5;208mSeed\x1b[0m - init, pid ");
    pulp.print("{d}\n", .{pulp.getpid()});
}

fn parsePolicy(s: []const u8) Policy {
    if (pulp.eql(s, "respawn")) return .respawn;
    if (pulp.eql(s, "essential")) return .essential;
    return .once;
}

fn loadConfig() void {
    const fd = pulp.open(CONF) catch {
        pulp.print("  {s} not found; starting the shell only\n", .{CONF});
        addService("juice", "/bin/juice", .essential);
        return;
    };
    defer pulp.close(fd);

    var buf: [1024]u8 = undefined;
    const n = pulp.read(@intCast(fd), &buf) catch 0;
    if (n == 0) return;

    var start: usize = 0;
    var i: usize = 0;
    while (i <= n) : (i += 1) {
        if (i < n and buf[i] != '\n') continue;
        const line = buf[start..i];
        start = i + 1;
        if (line.len == 0 or line[0] == '#') continue;

        var fields: [4][]const u8 = undefined;
        const count = pulp.tokenize(line, &fields);
        if (count < 2) continue;

        addService(
            fields[0],
            fields[1],
            if (count > 2) parsePolicy(fields[2]) else .once,
        );
    }
}

fn addService(name: []const u8, path: []const u8, policy: Policy) void {
    if (service_count >= MAX_SERVICES) return;
    var s = &services[service_count];
    s.* = .{};
    s.name_len = @min(name.len, s.name.len);
    @memcpy(s.name[0..s.name_len], name[0..s.name_len]);
    s.path_len = @min(path.len, s.path.len);
    @memcpy(s.path[0..s.path_len], path[0..s.path_len]);
    s.policy = policy;
    service_count += 1;
}

fn startService(s: *Service) void {
    s.pid = pulp.spawn(s.pathSlice()) catch {
        pulp.print("  \x1b[38;5;208m[fail]\x1b[0m {s} - cannot exec {s}\n", .{
            s.nameSlice(), s.pathSlice(),
        });
        s.dead = true;
        return;
    };
    pulp.print("  [ ok ] {s} started (pid {d})\n", .{ s.nameSlice(), s.pid });
}

/// The WPE WebKit trial's probes (docs/design/012).
fn wpeProbes() void {
        const glib_program = pulp.spawn("/bin/glib-probe") catch pulp.exit(211);
        const glib_code = pulp.wait(glib_program) catch pulp.exit(212);
        if (glib_code != 0) {
            pulp.print("runtime: FAIL GLib exit {d}\n", .{glib_code});
            pulp.exit(213);
        }
        pulp.puts("runtime: PASS GLib, GObject and GIO\n");
        const libs_program = pulp.spawn("/bin/wpe-libs-probe") catch pulp.exit(214);
        const libs_code = pulp.wait(libs_program) catch pulp.exit(215);
        if (libs_code != 0) {
            pulp.print("runtime: FAIL WPE libraries exit {d}\n", .{libs_code});
            pulp.exit(216);
        }
        pulp.puts("runtime: PASS WPE base libraries\n");
        const jsc_program = pulp.spawn("/bin/jsc-probe") catch pulp.exit(217);
        const jsc_code = pulp.wait(jsc_program) catch pulp.exit(218);
        if (jsc_code != 0) {
            pulp.print("runtime: FAIL JavaScriptCore exit {d}\n", .{jsc_code});
            pulp.exit(219);
        }
        pulp.puts("runtime: PASS JavaScriptCore\n");
    const https_program = pulp.spawn("/bin/https-probe") catch pulp.exit(223);
    const https_code = pulp.wait(https_program) catch pulp.exit(224);
    if (https_code != 0) {
        pulp.print("runtime: FAIL HTTPS exit {d}\n", .{https_code});
        pulp.exit(225);
    }
    pulp.puts("runtime: PASS HTTPS\n");
    const render_program = pulp.spawn("/bin/wpe-render") catch pulp.exit(226);
    const render_code = pulp.wait(render_program) catch pulp.exit(227);
    if (render_code != 0) {
        pulp.print("runtime: FAIL WPE WebKit render exit {d}\n", .{render_code});
        pulp.exit(228);
    }
    pulp.puts("runtime: PASS WPE WebKit render\n");
}

/// Run `path` `rounds` times, `together` copies at once, and require every
/// copy to exit with `expected`. Prints one PASS or FAIL line.
fn check(path: []const u8, rounds: usize, together: usize, expected: i64, label: []const u8) void {
    for (0..rounds) |_| {
        var pids: [8]i64 = undefined;
        for (pids[0..together]) |*pid| pid.* = pulp.spawn(path) catch {
            pulp.print("runtime: FAIL {s}: could not start {s}\n", .{ label, path });
            pulp.exit(230);
        };
        for (pids[0..together]) |pid| {
            const code = pulp.wait(pid) catch pulp.exit(231);
            if (code != expected) {
                pulp.print("runtime: FAIL {s}: {s} exit {d}, expected {d}\n", .{ label, path, code, expected });
                pulp.exit(232);
            }
        }
    }
    pulp.print("runtime: PASS {s}\n", .{label});
}

/// The runtime checks for the Arm64 system (docs/design/015, stage A2): the
/// programs that exist on Arm so far: the Zig ones and the C ones on musl.
/// C++ and the JIT's memory; with -Dwpe-probes, the browser's libraries,
/// JavaScriptCore, HTTPS and a WebKit render too.
fn armRuntime() void {
    check("/bin/vm-probe", 3, 1, 0, "repeated VM processes");
    check("/bin/fault-null", 1, 1, 142, "a null access ends only its program");
    check("/bin/fault-ro", 1, 1, 142, "a write to read-only memory ends only its program");
    check("/bin/fault-nx", 1, 1, 142, "running data ends only its program");
    check("/bin/fault-wx", 1, 1, 142, "writable and executable memory is refused");
    check("/bin/fault-opcode", 1, 1, 134, "an invalid instruction ends only its program");
    check("/bin/simd-probe", 2, 6, 0, "concurrent vector register isolation");
    check("/bin/tls-probe", 2, 6, 0, "per-thread TLS register across processors");
    check("/bin/futex-probe", 24, 1, 0, "24 shared-word wait/wake process cycles");
    check("/bin/thread-probe", 4, 2, 0, "multi-threaded programs: remote TLB, mutex, private TLS, VM churn and join");
    check("/bin/thread-exit-probe", 8, 1, 42, "program exit ends waiting, sleeping and spinning threads");
    check("/bin/thread-fault-probe", 4, 1, 142, "a faulting thread ends its whole program");
    check("/bin/thread-last-probe", 8, 1, 9, "a program outlives its first thread");
    check("/bin/reap-probe", 300, 1, 0, "300 child reaps and slot reuse");
    check("/bin/orphan-probe", 2, 6, 0, "orphan children are collected");
    check("/bin/fd-probe", 96, 1, 0, "private file descriptors and 96 exit cleanups");
    check("/bin/ipc-probe", 96, 1, 0, "96 IPC registry reuse, mappings and exit cleanups");
    check("/bin/musl-probe", 1, 1, 0, "C program on musl");
    check("/bin/file-probe", 1, 1, 0, "writable files in /tmp");
    check("/bin/thread-capacity", 1, 1, 0, "511 threads in one program");
    check("/bin/pipe-probe", 1, 1, 0, "pipes, eventfd and descriptor duplication");
    check("/bin/epoll-probe", 1, 1, 0, "epoll, poll and select");
    check("/bin/unix-probe", 1, 1, 0, "socket pairs and descriptor passing");
    check("/bin/spawn-probe", 1, 1, 0, "posix_spawn, working directories and cross-process descriptors");
    check("/bin/mmap-probe", 1, 1, 0, "lazily backed memory");
    check("/bin/shm-probe", 1, 1, 0, "shared memory and file mappings");
    check("/bin/random-probe", 1, 1, 0, "randomness and device files");
    check("/bin/signal-probe", 1, 1, 0, "POSIX signals");
    check("/bin/jit-alias-probe", 1, 1, 0, "JIT memory: code written and run through two mappings");
    check("/bin/cxx-probe", 1, 1, 0, "C++ program on libc++");
    if (pulp.wpe_probes) wpeProbes();
    pulp.puts("runtime: PASS all Arm64 checks\n");
}

export fn _start() callconv(.c) noreturn {
    banner();
    if (pulp.runtime_test and pulp.wpe_probes and pulp.wpe_first) wpeProbes();
    if (pulp.runtime_test and pulp.is_arm) armRuntime();
    if (pulp.runtime_test and !pulp.is_arm) {
        for (0..3) |_| {
            const probe = pulp.spawn("/bin/vm-probe") catch pulp.exit(90);
            const result = pulp.wait(probe) catch pulp.exit(91);
            if (result != 0) {
                pulp.puts("runtime: FAIL VM probe\n");
                pulp.exit(92);
            }
        }
        pulp.puts("runtime: PASS repeated VM processes\n");
        const faults = [_]struct { path: []const u8, code: i64 }{
            .{ .path = "/bin/fault-null", .code = 142 },
            .{ .path = "/bin/fault-ro", .code = 142 },
            .{ .path = "/bin/fault-nx", .code = 142 },
            .{ .path = "/bin/fault-opcode", .code = 134 },
            .{ .path = "/bin/fault-wx", .code = 142 },
        };
        for (faults) |fault| {
            const child = pulp.spawn(fault.path) catch pulp.exit(93);
            const code = pulp.wait(child) catch pulp.exit(94);
            if (code != fault.code) {
                pulp.print("runtime: FAIL {s} exit {d}\n", .{ fault.path, code });
                pulp.exit(95);
            }
        }
        pulp.puts("runtime: PASS null, read-only, NX, W^X and invalid-opcode containment\n");
        for (0..2) |_| {
            const child = pulp.spawn("/bin/jit-probe") catch pulp.exit(172);
            const code = pulp.wait(child) catch pulp.exit(173);
            if (code != 0) {
                pulp.print("runtime: FAIL JIT probe exit {d}\n", .{code});
                pulp.exit(174);
            }
        }
        pulp.puts("runtime: PASS W^X code generation across threads\n");
        const alias_program = pulp.spawn("/bin/jit-alias-probe") catch pulp.exit(240);
        const alias_code = pulp.wait(alias_program) catch pulp.exit(241);
        if (alias_code != 0) {
            pulp.print("runtime: FAIL dual-mapped JIT memory exit {d}\n", .{alias_code});
            pulp.exit(242);
        }
        pulp.puts("runtime: PASS dual-mapped JIT memory (W^X)\n");
        const c_program = pulp.spawn("/bin/musl-probe") catch pulp.exit(175);
        const c_code = pulp.wait(c_program) catch pulp.exit(176);
        if (c_code != 0) {
            pulp.print("runtime: FAIL musl C program exit {d}\n", .{c_code});
            pulp.exit(177);
        }
        pulp.puts("runtime: PASS C program on musl\n");
        const cxx_program = pulp.spawn("/bin/cxx-probe") catch pulp.exit(178);
        const cxx_code = pulp.wait(cxx_program) catch pulp.exit(179);
        if (cxx_code != 0) {
            pulp.print("runtime: FAIL libc++ program exit {d}\n", .{cxx_code});
            pulp.exit(180);
        }
        pulp.puts("runtime: PASS C++ program on libc++\n");
        const file_program = pulp.spawn("/bin/file-probe") catch pulp.exit(181);
        const file_code = pulp.wait(file_program) catch pulp.exit(182);
        if (file_code != 0) {
            pulp.print("runtime: FAIL writable files exit {d}\n", .{file_code});
            pulp.exit(183);
        }
        pulp.puts("runtime: PASS writable files in /tmp\n");
        const capacity_program = pulp.spawn("/bin/thread-capacity") catch pulp.exit(184);
        const capacity_code = pulp.wait(capacity_program) catch pulp.exit(185);
        if (capacity_code != 0) {
            pulp.print("runtime: FAIL thread capacity exit {d}\n", .{capacity_code});
            pulp.exit(186);
        }
        pulp.puts("runtime: PASS 511 threads in one program\n");
        const pipe_program = pulp.spawn("/bin/pipe-probe") catch pulp.exit(187);
        const pipe_code = pulp.wait(pipe_program) catch pulp.exit(188);
        if (pipe_code != 0) {
            pulp.print("runtime: FAIL pipes and descriptors exit {d}\n", .{pipe_code});
            pulp.exit(189);
        }
        pulp.puts("runtime: PASS pipes, eventfd and descriptor duplication\n");
        const epoll_program = pulp.spawn("/bin/epoll-probe") catch pulp.exit(190);
        const epoll_code = pulp.wait(epoll_program) catch pulp.exit(191);
        if (epoll_code != 0) {
            pulp.print("runtime: FAIL readiness exit {d}\n", .{epoll_code});
            pulp.exit(192);
        }
        pulp.puts("runtime: PASS epoll, poll and select\n");
        const unix_program = pulp.spawn("/bin/unix-probe") catch pulp.exit(193);
        const unix_code = pulp.wait(unix_program) catch pulp.exit(194);
        if (unix_code != 0) {
            pulp.print("runtime: FAIL socket pairs exit {d}\n", .{unix_code});
            pulp.exit(195);
        }
        pulp.puts("runtime: PASS socket pairs and descriptor passing\n");
        const spawn_program = pulp.spawn("/bin/spawn-probe") catch pulp.exit(196);
        const spawn_code = pulp.wait(spawn_program) catch pulp.exit(197);
        if (spawn_code != 0) {
            pulp.print("runtime: FAIL program launch exit {d}\n", .{spawn_code});
            pulp.exit(198);
        }
        pulp.puts("runtime: PASS posix_spawn, working directories and cross-process descriptors\n");
        const mmap_program = pulp.spawn("/bin/mmap-probe") catch pulp.exit(199);
        const mmap_code = pulp.wait(mmap_program) catch pulp.exit(200);
        if (mmap_code != 0) {
            pulp.print("runtime: FAIL lazily backed memory exit {d}\n", .{mmap_code});
            pulp.exit(201);
        }
        pulp.puts("runtime: PASS lazily backed memory for V8 and PartitionAlloc\n");
        const shm_program = pulp.spawn("/bin/shm-probe") catch pulp.exit(202);
        const shm_code = pulp.wait(shm_program) catch pulp.exit(203);
        if (shm_code != 0) {
            pulp.print("runtime: FAIL shared memory exit {d}\n", .{shm_code});
            pulp.exit(204);
        }
        pulp.puts("runtime: PASS shared memory and file mappings\n");
        const random_program = pulp.spawn("/bin/random-probe") catch pulp.exit(205);
        const random_code = pulp.wait(random_program) catch pulp.exit(206);
        if (random_code != 0) {
            pulp.print("runtime: FAIL randomness exit {d}\n", .{random_code});
            pulp.exit(207);
        }
        pulp.puts("runtime: PASS randomness and device files\n");
        const signal_program = pulp.spawn("/bin/signal-probe") catch pulp.exit(208);
        const signal_code = pulp.wait(signal_program) catch pulp.exit(209);
        if (signal_code != 0) {
            pulp.print("runtime: FAIL signals exit {d}\n", .{signal_code});
            pulp.exit(210);
        }
        pulp.puts("runtime: PASS POSIX signals\n");
        const inet_program = pulp.spawn("/bin/inet-probe") catch pulp.exit(220);
        const inet_code = pulp.wait(inet_program) catch pulp.exit(221);
        if (inet_code != 0) {
            pulp.print("runtime: FAIL internet sockets exit {d}\n", .{inet_code});
            pulp.exit(222);
        }
        pulp.puts("runtime: PASS internet sockets\n");
        // WPE WebKit trial (docs/design/012): only in -Dwpe-probes builds.
        if (pulp.wpe_probes and !pulp.wpe_first) wpeProbes();
        // Distinct live processes compete for two CPUs; a second wave checks
        // that later processes never inherit the previous users' register data.
        for (0..2) |_| {
            var pids: [6]i64 = undefined;
            for (&pids) |*pid| pid.* = pulp.spawn("/bin/simd-probe") catch pulp.exit(96);
            for (pids) |pid| {
                const code = pulp.wait(pid) catch pulp.exit(97);
                if (code != 0) {
                    pulp.print("runtime: FAIL SIMD process {d} exit {d}\n", .{ pid, code });
                    pulp.exit(98);
                }
            }
        }
        pulp.puts("runtime: PASS concurrent SIMD process isolation\n");
        for (0..2) |_| {
            var pids: [6]i64 = undefined;
            for (&pids) |*pid| pid.* = pulp.spawn("/bin/tls-probe") catch pulp.exit(139);
            for (pids) |pid| {
                const code = pulp.wait(pid) catch pulp.exit(140);
                if (code != 0) {
                    pulp.print("runtime: FAIL TLS process {d} exit {d}\n", .{ pid, code });
                    pulp.exit(141);
                }
            }
        }
        pulp.puts("runtime: PASS per-task FS TLS across two CPUs\n");
        for (0..24) |_| {
            const probe = pulp.spawn("/bin/futex-probe") catch pulp.exit(142);
            const code = pulp.wait(probe) catch pulp.exit(143);
            if (code != 0) {
                pulp.print("runtime: FAIL shared-word probe exit {d}\n", .{code});
                pulp.exit(144);
            }
        }
        pulp.puts("runtime: PASS 24 shared-word wait/wake process cycles\n");
        var c_probes: [4]i64 = undefined;
        for (&c_probes) |*pid| pid.* = pulp.spawn("/bin/c-abi-probe") catch pulp.exit(99);
        for (c_probes) |pid| {
            const code = pulp.wait(pid) catch pulp.exit(100);
            if (code != 0) pulp.exit(101);
        }
        pulp.puts("runtime: PASS freestanding C floating-point ABI\n");
        var cxx_probes: [4]i64 = undefined;
        for (&cxx_probes) |*pid| pid.* = pulp.spawn("/bin/cxx-abi-probe") catch pulp.exit(148);
        for (cxx_probes) |pid| {
            if ((pulp.wait(pid) catch pulp.exit(149)) != 0) pulp.exit(150);
        }
        pulp.puts("runtime: PASS freestanding C++ language ABI\n");
        // Two multi-threaded programs at once, four times over.
        for (0..4) |_| {
            var pids: [2]i64 = undefined;
            for (&pids) |*pid| pid.* = pulp.spawn("/bin/thread-probe") catch pulp.exit(151);
            for (pids) |pid| {
                const code = pulp.wait(pid) catch pulp.exit(152);
                if (code != 0) {
                    pulp.print("runtime: FAIL thread probe {d} exit {d}\n", .{ pid, code });
                    pulp.exit(153);
                }
            }
        }
        pulp.puts("runtime: PASS multi-threaded programs: remote TLB, mutex, private TLS, VM churn and join\n");
        for (0..8) |_| {
            const child = pulp.spawn("/bin/thread-exit-probe") catch pulp.exit(154);
            const code = pulp.wait(child) catch pulp.exit(155);
            if (code != 42) {
                pulp.print("runtime: FAIL thread exit probe exit {d}\n", .{code});
                pulp.exit(156);
            }
        }
        pulp.puts("runtime: PASS program exit ends futex, port, console, wait, sleeping and spinning threads\n");
        for (0..4) |_| {
            const child = pulp.spawn("/bin/thread-fault-probe") catch pulp.exit(157);
            const code = pulp.wait(child) catch pulp.exit(158);
            if (code != 142) {
                pulp.print("runtime: FAIL thread fault probe exit {d}\n", .{code});
                pulp.exit(159);
            }
        }
        pulp.puts("runtime: PASS a faulting thread ends its whole program\n");
        for (0..8) |_| {
            const child = pulp.spawn("/bin/thread-last-probe") catch pulp.exit(160);
            const code = pulp.wait(child) catch pulp.exit(161);
            if (code != 9) {
                pulp.print("runtime: FAIL last-thread probe exit {d}\n", .{code});
                pulp.exit(162);
            }
        }
        pulp.puts("runtime: PASS a program outlives its first thread and exits with the last thread's status\n");
        for (0..2) |_| {
            const child = pulp.spawn("/bin/net-thread-probe") catch pulp.exit(163);
            const code = pulp.wait(child) catch pulp.exit(164);
            if (code != 0) {
                pulp.print("runtime: FAIL network thread probe exit {d}\n", .{code});
                pulp.exit(165);
            }
        }
        pulp.puts("runtime: PASS threads share the network stack and long network waits accept shootdowns\n");
        for (0..3) |_| {
            const started = pulp.uptimeMs();
            const child = pulp.spawn("/bin/net-exit-probe") catch pulp.exit(166);
            const code = pulp.wait(child) catch pulp.exit(167);
            const elapsed = pulp.uptimeMs() - started;
            if (code != 7 or elapsed >= 2500) {
                pulp.print("runtime: FAIL network exit probe exit {d} after {d} ms\n", .{ code, elapsed });
                pulp.exit(168);
            }
        }
        pulp.puts("runtime: PASS program exit interrupts a network wait\n");
        for (0..2) |_| {
            const child = pulp.spawn("/bin/tcp-probe") catch pulp.exit(169);
            const code = pulp.wait(child) catch pulp.exit(170);
            if (code != 0) {
                pulp.print("runtime: FAIL TCP probe exit {d}\n", .{code});
                pulp.exit(171);
            }
        }
        pulp.puts("runtime: TCP probes finished\n");
        // More concurrent programs than the table admits must be possible over
        // the machine's lifetime once each child has been waited/reaped.
        for (0..300) |_| {
            const child = pulp.spawn("/bin/reap-probe") catch pulp.exit(102);
            if ((pulp.wait(child) catch pulp.exit(103)) != 0) pulp.exit(104);
            if (pulp.syscall2(pulp.NR.wait, @bitCast(child), 1) != -10) pulp.exit(105);
        }
        if (pulp.syscall2(pulp.NR.wait, 1, 1) != -10) pulp.exit(106);
        pulp.puts("runtime: PASS 300 child reaps, slot reuse and wait ownership\n");
        // The kernel admits 256 programs alive or awaiting collection.
        var children: [300]i64 = undefined;
        var child_count: usize = 0;
        while (child_count < children.len) {
            const child = pulp.spawn("/bin/reap-probe") catch |err| {
                if (err != error.NoMemory) pulp.exit(107);
                break;
            };
            children[child_count] = child;
            child_count += 1;
        }
        if (child_count < 200 or child_count >= 256) pulp.exit(108);
        for (children[0..child_count]) |child| {
            if ((pulp.wait(child) catch pulp.exit(109)) != 0) pulp.exit(110);
        }
        const reused = pulp.spawn("/bin/reap-probe") catch pulp.exit(111);
        if ((pulp.wait(reused) catch pulp.exit(112)) != 0) pulp.exit(113);
        pulp.puts("runtime: PASS full task table rejects spawn and recovers after reaping\n");
        // Repeated waves exceed the registry's lifetime capacity. Each parent
        // abandons two children, one short-lived and one still running.
        for (0..pulp.runtime_orphan_waves) |_| {
            var parents: [12]i64 = undefined;
            for (&parents) |*pid| pid.* = pulp.spawn("/bin/orphan-probe") catch |err| {
                pulp.print("runtime: orphan spawn failed {s}\n", .{@errorName(err)});
                pulp.exit(114);
            };
            for (parents) |pid| {
                const code = pulp.wait(pid) catch pulp.exit(115);
                if (code != 0) {
                    pulp.print("runtime: orphan parent {d} exit {d}\n", .{ pid, code });
                    pulp.exit(116);
                }
            }
            pulp.sleepMs(250);
        }
        const after_orphans = pulp.spawn("/bin/reap-probe") catch pulp.exit(117);
        if ((pulp.wait(after_orphans) catch pulp.exit(118)) != 0) pulp.exit(119);
        pulp.print("runtime: PASS orphan children are collected across {d} parent exits\n", .{pulp.runtime_orphan_waves * 12});
        const parent_fd = pulp.open("/etc/motd") catch pulp.exit(120);
        var text: [4]u8 = undefined;
        if ((pulp.read(@intCast(parent_fd), &text) catch pulp.exit(121)) != 4 or
            !std.mem.eql(u8, &text, "Welc")) pulp.exit(122);
        for (0..96) |_| {
            const child = pulp.spawn("/bin/fd-probe") catch pulp.exit(123);
            if ((pulp.wait(child) catch pulp.exit(124)) != 0) pulp.exit(125);
        }
        if ((pulp.read(@intCast(parent_fd), &text) catch pulp.exit(126)) != 4 or
            !std.mem.eql(u8, &text, "ome ")) pulp.exit(127);
        pulp.close(parent_fd);
        pulp.puts("runtime: PASS private file descriptors and 96 exit cleanups\n");
        const parent_udp = pulp.udpOpen(0) catch pulp.exit(128);
        if (parent_udp != 0) pulp.exit(129);
        for (0..48) |_| {
            const child = pulp.spawn("/bin/socket-probe") catch pulp.exit(130);
            if ((pulp.wait(child) catch pulp.exit(131)) != 0) pulp.exit(132);
        }
        var datagram: [1]u8 = undefined;
        if (pulp.syscall3(pulp.NR.udp_recv, @bitCast(parent_udp), @intFromPtr(&datagram), 1) != -11) pulp.exit(133);
        pulp.udpClose(parent_udp);
        const reopened_udp = pulp.udpOpen(0) catch pulp.exit(134);
        if (reopened_udp != 0) pulp.exit(135);
        pulp.udpClose(reopened_udp);
        pulp.puts("runtime: PASS private UDP sockets and 48 exit cleanups\n");
        for (0..96) |_| {
            const child = pulp.spawn("/bin/ipc-probe") catch pulp.exit(136);
            const code = pulp.wait(child) catch pulp.exit(137);
            if (code != 0) {
                pulp.print("runtime: FAIL IPC probe exit {d}\n", .{code});
                pulp.exit(138);
            }
        }
        pulp.puts("runtime: PASS 96 IPC registry reuse, mappings and exit cleanups\n");
    }
    loadConfig();

    pulp.print("  {d} service(s) configured\n\n", .{service_count});

    var i: usize = 0;
    while (i < service_count) : (i += 1) startService(&services[i]);

    pulp.puts("\n");

    // Supervise by polling every service without blocking, then sleeping.
    // Waiting on each in turn does not work: greetd never exits, so a blocking
    // wait on it would mean never noticing that the shell had died.
    while (true) {
        var alive: usize = 0;

        i = 0;
        while (i < service_count) : (i += 1) {
            const s = &services[i];
            if (s.dead or s.pid < 0) continue;

            const result = pulp.waitNoHang(s.pid) catch {
                s.dead = true;
                continue;
            };

            const code = result orelse {
                alive += 1; // still running
                continue;
            };

            switch (s.policy) {
                .once => {
                    pulp.print("  {s} finished ({d})\n", .{ s.nameSlice(), code });
                    s.dead = true;
                },
                .respawn, .essential => {
                    s.restarts += 1;
                    if (s.restarts > MAX_RESTARTS) {
                        pulp.print("  {s} failed {d} times; giving up\n", .{
                            s.nameSlice(), s.restarts,
                        });
                        s.dead = true;
                        continue;
                    }
                    pulp.print("\n  seed: {s} exited ({d}); restarting\n", .{
                        s.nameSlice(), code,
                    });
                    startService(s);
                    alive += 1;
                },
            }
        }

        if (alive == 0) {
            pulp.puts("\n  seed: no services left to supervise.\n");
            pulp.exit(0);
        }

        pulp.sleepMs(200);
    }
}
