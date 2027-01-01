//! Live civil clock. Monotonic uptime remains a separate diagnostics API.
const pulp = @import("pulp");
const libpeel = @import("libpeel");
const typography = @import("typography");
const ui = @import("ui");
const std = @import("std");
var background: [360 * 210 * 4]u32 = undefined;
var staging: [360 * 210 * 4]u32 = undefined;
/// The card everything is on; drawn once for each theme.
fn prepare(win: libpeel.Window) void {
    var s = ui.surface(&win);
    s.pixels = &background;
    const T = ui.Tone;
    s.fill(.{ .x = 0, .y = 0, .w = 360, .h = 210 }, T.base);
    ui.cardSurface(&s, .{ .x = 20, .y = 18, .w = 320, .h = 172 });
    s.hairline(42, 139, 276, false, T.hairline, 255);
    ui.icon(&s, .clock, 278, 30, 40);
}
export fn _start() callconv(.c) noreturn {
    const win = libpeel.createWindow("Clock", 360, 210, 460, 390) catch pulp.exit(1);
    pulp.print("clock: got window {d} ({d}x{d})\n", .{ win.id, win.width, win.height });
    var last: ?u64 = null;
    var painted = false;
    var frame = win;
    frame.pixels = &background;
    _ = ui.setTheme(win.theme);
    prepare(win);
    frame.pixels = &staging;
    const length: usize = @intCast(win.stride * win.height * win.scale);
    var msg: [64]u8 = undefined;
    while (true) {
        while (true) {
            const event = pulp.portRecvMsg(win.reply, &msg, false) catch break;
            if (event.len == 0) break;
            if (event.opcode == libpeel.proto.Op.appearance and event.len >= 4 and ui.setTheme(std.mem.readInt(u32, msg[0..4], .little))) {
                prepare(win);
                painted = false;
            }
            if (event.opcode == libpeel.proto.Op.close_requested) {
                win.destroy();
                pulp.puts("clock: closed\n");
                pulp.exit(0);
            }
        }
        const T = ui.Tone;
        const seconds = pulp.wallTime();
        if (!painted or seconds != last) {
            last = seconds;
            // Card and gradient are immutable. Build time text privately and
            // publish only the changed digits, not 75,600 logical pixels.
            @memcpy(staging[0..length], background[0..length]);
            if (seconds) |value| {
                const date = pulp.calendar.fromEpoch(value, pulp.timezoneMinutes());
                var buf: [64]u8 = undefined;
                const label = pulp.calendar.dateText(&buf, date);
                typography.drawText(&frame, label, 42, 49, typography.strong, T.secondary);
                const clock = pulp.calendar.clockText(&buf, date);
                typography.drawText(&frame, clock, @divTrunc(win.width - typography.textWidth(clock, 3), 2), 85, typography.large, T.text);
                const offset = pulp.timezoneMinutes();
                const tz = std.fmt.bufPrint(&buf, "{d}  /  UTC{s}{d:0>2}:{d:0>2}", .{ date.year, if (offset < 0) "-" else "+", @abs(offset) / 60, @abs(offset) % 60 }) catch "";
                typography.drawText(&frame, tz, 42, 160, 1, T.secondary);
            } else typography.drawText(&frame, "Hardware clock unavailable", 36, 88, 1, T.secondary);
            const dirty = if (painted) ui.gfx.changedPixelBounds(win.pixels[0..length], staging[0..length], win.stride, win.scale) else ui.Rect{ .x = 0, .y = 0, .w = win.width, .h = win.height };
            ui.publishRegion(&win, staging[0..length], dirty);
            painted = true;
        }
        pulp.sleepMs(100);
    }
}
