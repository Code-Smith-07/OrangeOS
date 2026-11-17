//! virtio-input: the virtual machine's keyboard, mouse and tablet.
//!
//! Devices send Linux input events (type, code, value). They become the
//! same events the PS/2 and USB drivers produce (drivers/input/event.zig),
//! so Peel cannot tell which machine it runs on:
//!   - keys: Linux key codes 1 to 88 are the PC keyboard's scan codes
//!     already; the extended keys (arrows, Home, right Ctrl, ...) are mapped
//!     to their 0xE0-prefixed scan codes;
//!   - a mouse reports movement; a tablet reports a position, turned into
//!     movement from the last position, scaled to the screen.

const mmio = @import("mmio.zig");
const event = @import("../input/event.zig");

const EV_SYN: u16 = 0;
const EV_KEY: u16 = 1;
const EV_REL: u16 = 2;
const EV_ABS: u16 = 3;
const REL_X: u16 = 0;
const REL_Y: u16 = 1;
const REL_WHEEL: u16 = 8;
const ABS_X: u16 = 0;
const ABS_Y: u16 = 1;
const BTN_LEFT: u16 = 0x110;
const BTN_RIGHT: u16 = 0x111;
const BTN_MIDDLE: u16 = 0x112;

const CFG_SELECT = 0;
const CFG_SUBSEL = 1;
const CFG_SIZE = 2;
const CFG_DATA = 8;
const CFG_ABS_INFO: u8 = 0x12;

const SLOTS = 64;

const Event = extern struct { kind: u16, code: u16, value: u32 };

const Device = struct {
    dev: mmio.Device,
    queue: mmio.Queue,
    memory: mmio.Dma,
    slot_of: [128]u16 = undefined,
    // Pointer state, gathered until EV_SYN.
    dx: i32 = 0,
    dy: i32 = 0,
    wheel: i32 = 0,
    moved: bool = false,
    abs_max: [2]u32 = .{ 32767, 32767 },
    abs_now: [2]i64 = .{ -1, -1 },
    abs_last: [2]i64 = .{ -1, -1 },
};

var devices: [4]Device = undefined;
var count: usize = 0;
var buttons: u8 = 0;

/// The screen size a tablet's position is scaled to (the display sets it).
pub var screen_width: u32 = 1280;
pub var screen_height: u32 = 800;

fn post(d: *Device, slot: u16) void {
    const id = d.queue.submit(&.{.{ .phys = d.memory.phys + @as(u64, slot) * @sizeOf(Event), .len = @sizeOf(Event), .device_writes = true }}) orelse return;
    d.slot_of[id] = slot;
}

fn absMax(dev: mmio.Device, axis: u8) u32 {
    dev.setConfig8(CFG_SELECT, CFG_ABS_INFO);
    dev.setConfig8(CFG_SUBSEL, axis);
    if (dev.config8(CFG_SIZE) < 8) return 32767;
    const max = dev.config32(CFG_DATA + 4);
    return if (max == 0) 32767 else max;
}

pub fn init(dev: mmio.Device) bool {
    if (count == devices.len) return false;
    _ = dev.begin(0) catch return false;
    const d = &devices[count];
    d.* = .{
        .dev = dev,
        .queue = dev.queue(0, SLOTS) catch return false,
        .memory = mmio.Dma.alloc(0) catch return false,
    };
    d.abs_max = .{ absMax(dev, 0), absMax(dev, 1) };
    dev.ready();
    for (0..SLOTS) |slot| post(d, @intCast(slot));
    dev.notify(0);
    count += 1;
    return true;
}

pub fn present() bool {
    return count > 0;
}

/// Linux key code to PC scan code; bit 8 marks the 0xE0 prefix.
fn scanCode(code: u16) ?u16 {
    if (code >= 1 and code <= 88 and code != 84) return code; // the main block
    return switch (code) {
        96 => 0x11C, // keypad Enter
        97 => 0x11D, // right Ctrl
        98 => 0x135, // keypad /
        99 => 0x137, // Print Screen
        100 => 0x138, // right Alt
        102 => 0x147, // Home
        103 => 0x148, // Up
        104 => 0x149, // Page Up
        105 => 0x14B, // Left
        106 => 0x14D, // Right
        107 => 0x14F, // End
        108 => 0x150, // Down
        109 => 0x151, // Page Down
        110 => 0x152, // Insert
        111 => 0x153, // Delete
        125 => 0x15B, // left Command / Windows
        126 => 0x15C, // right Command / Windows
        127 => 0x15D, // Menu
        else => null,
    };
}

fn buttonBit(code: u16) u8 {
    return switch (code) {
        BTN_LEFT => 1,
        BTN_RIGHT => 2,
        BTN_MIDDLE => 4,
        else => 0,
    };
}

fn pushPointer(d: *Device) void {
    // A tablet: movement from the last position, in screen pixels.
    if (d.abs_now[0] >= 0 and d.abs_now[1] >= 0) {
        const x = @divTrunc(d.abs_now[0] * screen_width, d.abs_max[0] + 1);
        const y = @divTrunc(d.abs_now[1] * screen_height, d.abs_max[1] + 1);
        if (d.abs_last[0] >= 0) {
            d.dx += @intCast(x - d.abs_last[0]);
            d.dy += @intCast(y - d.abs_last[1]);
        } else {
            // First report: the cursor starts where Peel puts it (the
            // middle); move from there.
            d.dx += @intCast(x - screen_width / 2);
            d.dy += @intCast(y - screen_height / 2);
        }
        if (d.dx != 0 or d.dy != 0) d.moved = true;
        d.abs_last = .{ x, y };
    }
    if (d.moved) {
        event.pushMouse(.{ .dx = d.dx, .dy = d.dy, .left = buttons & 1 != 0, .right = buttons & 2 != 0, .middle = buttons & 4 != 0 });
    }
    if (d.wheel != 0) event.pushWheel(-d.wheel); // Linux: positive is away from the user
    d.dx = 0;
    d.dy = 0;
    d.wheel = 0;
    d.moved = false;
}

fn handle(d: *Device, e: Event) void {
    switch (e.kind) {
        EV_KEY => {
            const pressed = e.value != 0;
            const bit = buttonBit(e.code);
            if (bit != 0) {
                if (pressed) buttons |= bit else buttons &= ~bit;
                d.moved = true; // report the button change at EV_SYN
            } else if (scanCode(e.code)) |sc| {
                // A repeat (value 2) arrives as another press, as a PC
                // keyboard's typematic repeat does.
                event.pushKey(.{ .code = @truncate(sc), .extended = sc & 0x100 != 0, .pressed = pressed });
            }
        },
        EV_REL => {
            const v: i32 = @bitCast(e.value);
            switch (e.code) {
                REL_X => d.dx += v,
                REL_Y => d.dy += v,
                REL_WHEEL => d.wheel += v,
                else => {},
            }
            if (e.code == REL_X or e.code == REL_Y) d.moved = true;
        },
        EV_ABS => if (e.code == ABS_X or e.code == ABS_Y) {
            d.abs_now[e.code] = e.value;
        },
        EV_SYN => pushPointer(d),
        else => {},
    }
}

/// Drain every device's events. Called often (the input thread).
pub fn poll() void {
    for (devices[0..count]) |*d| {
        var got = false;
        while (d.queue.poll()) |done| {
            const slot = d.slot_of[done.id];
            const e = @as(*const volatile Event, @ptrCast(@alignCast(d.memory.bytes + @as(usize, slot) * @sizeOf(Event)))).*;
            handle(d, e);
            post(d, slot);
            got = true;
        }
        if (got) {
            d.dev.acknowledge();
            d.dev.notify(0);
        }
    }
}
