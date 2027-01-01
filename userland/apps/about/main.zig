//! About Orange OS: a quiet system identity and version card.
const pulp = @import("pulp");
const libpeel = @import("libpeel");
const ui = @import("ui");
var background: [420 * 338 * 4]u32 = undefined;
var staging: [420 * 338 * 4]u32 = undefined;
const done = [_]ui.Button{.{ .id = 1, .rect = .{ .x = 280, .y = 282, .w = 112, .h = 36 } }};
fn prepare(win: *const libpeel.Window) void {
    var s = ui.surface(win);
    s.pixels = &background;
    const T = ui.Tone;
    s.fill(.{ .x = 0, .y = 0, .w = 420, .h = 338 }, T.base);
    ui.icon(&s, .welcome, 24, 22, 76);
    ui.label(&s, "Orange OS", 116, 36, ui.Text.heading, T.text);
    ui.label(&s, "Daybreak desktop", 117, 74, 1, T.secondary);
    ui.cardSurface(&s, .{ .x = 24, .y = 122, .w = 372, .h = 130 });
    const keys = [_][]const u8{ "Version", "Architecture", "Kernel", "Desktop" };
    const values = [_][]const u8{ "0.1.0", if (pulp.is_arm) "Arm 64-bit / arm64" else "Intel 64-bit / x86_64", "Zest + CitrusFS", "Peel + native apps" };
    for (keys, values, 0..) |key, value, i| {
        const y = 140 + @as(i32, @intCast(i)) * 29;
        ui.label(&s, key, 39, y, 1, T.secondary);
        ui.label(&s, value, 169, y, ui.Text.menu, T.text);
        if (i < 3) s.hairline(39, y + 19, 342, false, T.hairline, 255);
    }
    ui.label(&s, "Independent by design.", 26, 286, ui.Text.strong, T.text);
    ui.label(&s, "Built from the kernel up.", 26, 305, 1, T.secondary);
}
fn paint(win: *const libpeel.Window, pointer: ui.Pointer, full: bool) void {
    var s = ui.surface(win);
    s.pixels = &staging;
    const r = if (full) ui.Rect{ .x = 0, .y = 0, .w = win.width, .h = win.height } else ui.Rect{ .x = done[0].rect.x - 5, .y = done[0].rect.y - 4, .w = done[0].rect.w + 10, .h = done[0].rect.h + 10 };
    var y = r.y * win.scale;
    while (y < r.bottom() * win.scale) : (y += 1) {
        const start: usize = @intCast(y * win.stride + r.x * win.scale);
        const n: usize = @intCast(r.w * win.scale);
        @memcpy(staging[start..][0..n], background[start..][0..n]);
    }
    ui.pushButton(&s, done[0].rect, "Done", true, ui.ControlState.of(pointer, 1));
    ui.publishRegion(win, &staging, r);
    if (pulp.desktop_profile) pulp.puts("about: painted\n");
}
export fn _start() callconv(.c) noreturn {
    const win = libpeel.createWindow("About Orange OS", 420, 338, 440, 220) catch pulp.exit(1);
    _ = ui.setTheme(win.theme);
    var pointer: ui.Pointer = .{};
    prepare(&win);
    paint(&win, pointer, true);
    var buf: [128]u8 = undefined;
    while (true) {
        const previous = pointer;
        var dirty = false;
        while (true) {
            const m = pulp.portRecvMsg(win.reply, &buf, false) catch break;
            if (m.len == 0) break;
            if (m.opcode == libpeel.proto.Op.close_requested) {
                win.destroy();
                pulp.exit(0);
            }
            if (m.opcode == libpeel.proto.Op.appearance and m.len >= 4) {
                if (ui.setTheme(@import("std").mem.readInt(u32, buf[0..4], .little))) {
                    prepare(&win);
                    paint(&win, pointer, true);
                }
                continue;
            }
            if (m.opcode != libpeel.proto.Op.input or m.len < @sizeOf(libpeel.proto.Input)) continue;
            const ev: *align(1) const libpeel.proto.Input = @ptrCast(&buf);
            if (ev.kind != pulp.EV_MOUSE) continue;
            const old = pointer;
            if (pointer.update(ev.x, ev.y, ev.code, &done) == 1) {
                win.destroy();
                pulp.exit(0);
            }
            dirty = dirty or pointer.visualChanged(old);
        }
        if (dirty and pointer.visualChanged(previous)) paint(&win, pointer, false);
        pulp.sleepMs(16);
    }
}
