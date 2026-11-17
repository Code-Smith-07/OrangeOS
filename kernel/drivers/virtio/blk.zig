//! virtio-blk: the virtual machine's disk.
//!
//! One request at a time (the block layer already serializes them), through
//! a 64 KB bounce buffer, completion polled. Writes reach the disk image on
//! the host, so they survive a restart.

const block = @import("../block/block.zig");
const mmio = @import("mmio.zig");

const T_IN: u32 = 0; // read
const T_OUT: u32 = 1; // write
const T_FLUSH: u32 = 4;
const F_FLUSH: u64 = 1 << 9;
const S_OK: u8 = 0;

const CHUNK_SECTORS = 128; // 64 KB

const Disk = struct {
    dev: mmio.Device,
    queue: mmio.Queue,
    header: mmio.Dma, // header at 0, status byte at 64
    buffer: mmio.Dma,
    can_flush: bool,
};

var disks: [4]Disk = undefined;
var disk_count: usize = 0;

const Header = extern struct { kind: u32, reserved: u32, sector: u64 };

fn run(d: *Disk, kind: u32, sector: u64, bytes: u32) block.Error!void {
    const header: *volatile Header = @ptrCast(@alignCast(d.header.bytes));
    header.* = .{ .kind = kind, .reserved = 0, .sector = sector };
    const status: *volatile u8 = @ptrCast(d.header.bytes + 64);
    status.* = 0xFF;
    var parts: [3]mmio.Part = undefined;
    var n: usize = 0;
    parts[n] = .{ .phys = d.header.phys, .len = @sizeOf(Header), .device_writes = false };
    n += 1;
    if (bytes != 0) {
        parts[n] = .{ .phys = d.buffer.phys, .len = bytes, .device_writes = kind == T_IN };
        n += 1;
    }
    parts[n] = .{ .phys = d.header.phys + 64, .len = 1, .device_writes = true };
    n += 1;
    _ = d.queue.submit(parts[0..n]) orelse return block.Error.IoError;
    d.dev.notify(d.queue.index);
    var spins: u64 = 0;
    while (d.queue.poll() == null) : (spins += 1) {
        if (spins > 2_000_000_000) return block.Error.Timeout;
        @import("../../arch/arch.zig").io.pause();
    }
    d.dev.acknowledge();
    if (status.* != S_OK) return block.Error.IoError;
}

fn read(ctx: *anyopaque, lba: u64, count: u32, buf: [*]u8) block.Error!void {
    const d: *Disk = @ptrCast(@alignCast(ctx));
    var done: u32 = 0;
    while (done < count) {
        const n = @min(count - done, CHUNK_SECTORS);
        const bytes = n * block.SECTOR_SIZE;
        try run(d, T_IN, lba + done, @intCast(bytes));
        @memcpy(buf[done * block.SECTOR_SIZE ..][0..bytes], d.buffer.bytes[0..bytes]);
        done += n;
    }
}

fn write(ctx: *anyopaque, lba: u64, count: u32, buf: [*]const u8) block.Error!void {
    const d: *Disk = @ptrCast(@alignCast(ctx));
    var done: u32 = 0;
    while (done < count) {
        const n = @min(count - done, CHUNK_SECTORS);
        const bytes = n * block.SECTOR_SIZE;
        @memcpy(d.buffer.bytes[0..bytes], buf[done * block.SECTOR_SIZE ..][0..bytes]);
        try run(d, T_OUT, lba + done, @intCast(bytes));
        done += n;
    }
}

fn flush(ctx: *anyopaque) block.Error!void {
    const d: *Disk = @ptrCast(@alignCast(ctx));
    if (!d.can_flush) return block.Error.NotSupported;
    try run(d, T_FLUSH, 0, 0);
}

/// Register the disk behind `dev` as vdN. Returns it, or null on failure.
pub fn init(dev: mmio.Device) ?*block.Device {
    if (disk_count == disks.len) return null;
    const agreed = dev.begin(F_FLUSH) catch return null;
    const d = &disks[disk_count];
    d.* = .{
        .dev = dev,
        .queue = dev.queue(0, 16) catch return null,
        .header = mmio.Dma.alloc(0) catch return null,
        .buffer = mmio.Dma.alloc(4) catch return null,
        .can_flush = agreed & F_FLUSH != 0,
    };
    dev.ready();
    const sectors = @as(u64, dev.config32(0)) | (@as(u64, dev.config32(4)) << 32);
    var name_buf = [_]u8{ 'v', 'd', '0' + @as(u8, @intCast(disk_count)) };
    const name = block.makeName(&name_buf);
    disk_count += 1;
    return block.register(.{
        .name = name.buf,
        .name_len = name.len,
        .ctx = d,
        .ops = .{ .read = read, .write = write, .flush = flush },
        .sectors = sectors,
    });
}
