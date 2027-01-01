//! Grove: a calm launch surface, using the same artwork as the dock.
const pulp = @import("pulp");
const libpeel = @import("libpeel");
const ui = @import("ui");
// Build complete frames privately. The compositor must never observe our
// wallpaper/blur/card construction in the shared client surface.
var staging: [430 * 382 * 4]u32 = undefined;
var background: [430 * 382 * 4]u32 = undefined;
const targets = [_]ui.Button{
    .{ .id = 1, .rect = .{ .x = 24, .y = 206, .w = 118, .h = 92 } },
    .{ .id = 2, .rect = .{ .x = 156, .y = 206, .w = 118, .h = 92 } },
    .{ .id = 3, .rect = .{ .x = 288, .y = 206, .w = 118, .h = 92 } },
    .{ .id = 4, .rect = .{ .x = 24, .y = 314, .w = 382, .h = 48 } },
    .{ .id = 5, .rect = .{ .x = 24, .y = 156, .w = 118, .h = 28 } },
    .{ .id = 6, .rect = .{ .x = 156, .y = 156, .w = 118, .h = 28 } },
    .{ .id = 7, .rect = .{ .x = 288, .y = 156, .w = 118, .h = 28 } },
};
fn prepare(win: *const libpeel.Window) void {
    var s = ui.surface(win);
    s.pixels = &background;
    // Build the editorial header once. Hover never recomputes a backdrop,
    // blur or full-window frame; each launch control has isolated damage.
    const T = ui.Tone;
    s.fill(.{ .x = 0, .y = 0, .w = 430, .h = 382 }, T.canvas);
    ui.icon(&s, .welcome, 24, 29, 72);
    ui.label(&s, "Orange OS", 110, 42, ui.Text.heading, T.text);
    ui.label(&s, "Your desktop, ready to work.", 111, 80, 1, T.secondary);
    s.hairline(24, 130, 382, false, T.hairline, 255);
    ui.label(&s, "Open an application", 24, 192, ui.Text.section, T.secondary);
}
fn control(s: *ui.Surface, t: ui.Button, pointer: ui.Pointer) void {
    const hover = pointer.hover == t.id;
    const pressed = pointer.pressed == t.id;
    const T = ui.Tone;
    if (t.id <= 3) {
        const kinds = [_]ui.Icon{ .files, .terminal, .clock };
        const titles = [_][]const u8{ "Files", "Terminal", "Clock" };
        if (hover or pressed) s.rounded(t.rect, 12, if (pressed) T.pressed else T.hover, 255);
        ui.icon(s, kinds[t.id - 1], t.rect.x + 32, t.rect.y + 6, 54);
        const title = titles[t.id - 1];
        ui.label(s, title, t.rect.x + @divTrunc(t.rect.w - ui.textWidth(title, 1), 2), t.rect.y + 74, 1, T.text);
    } else if (t.id == 4) {
        if (pressed) ui.sunken(s, t.rect, 12, T.pressed) else ui.raised(s, t.rect, 12, if (hover) T.hover else if (T.dark) T.raised else T.card);
        ui.icon(s, .appearance, t.rect.x + 12, t.rect.y + 8, 30);
        ui.label(s, "Appearance", t.rect.x + 54, t.rect.y + 11, ui.Text.strong, T.text);
        ui.label(s, "Wallpaper and appearance", t.rect.x + 54, t.rect.y + 29, 1, T.secondary);
        ui.iconTint(s, .chevron_right, t.rect.right() - 27, t.rect.y + 15, 18, T.secondary);
    } else {
        const kinds = [_]ui.Icon{ .windows, .trash, .about };
        const names = [_][]const u8{ "Windows", "Trash", "About" };
        if (hover or pressed) s.rounded(t.rect, 8, if (pressed) T.pressed else T.hover, 255);
        ui.icon(s, kinds[t.id - 5], t.rect.x + 8, t.rect.y + 4, 20);
        ui.label(s, names[t.id - 5], t.rect.x + 36, t.rect.y + 10, 1, T.text);
    }
}
fn paint(win: *const libpeel.Window, pointer: ui.Pointer, previous: ?ui.Pointer) void {
    var s = ui.surface(win);
    s.pixels = &staging;
    if (previous == null) {
        const length: usize = @intCast(win.stride * win.height * win.scale);
        @memcpy(staging[0..length], background[0..length]);
        for (targets) |t| control(&s, t, pointer);
        ui.publishRegion(win, staging[0..length], .{ .x = 0, .y = 0, .w = win.width, .h = win.height });
    } else for (targets) |t| {
        const old = previous.?;
        if ((old.hover == t.id) == (pointer.hover == t.id) and (old.pressed == t.id) == (pointer.pressed == t.id)) continue;
        // With the room a raised key's shadow takes.
        const r = if (t.id == 4) ui.Rect{ .x = t.rect.x - 5, .y = t.rect.y - 4, .w = t.rect.w + 10, .h = t.rect.h + 10 } else t.rect;
        var y = r.y * win.scale;
        while (y < r.bottom() * win.scale) : (y += 1) {
            const start: usize = @intCast(y * win.stride + r.x * win.scale);
            const n: usize = @intCast(r.w * win.scale);
            @memcpy(staging[start..][0..n], background[start..][0..n]);
        }
        control(&s, t, pointer);
        ui.publishRegion(win, &staging, r);
    }
    if (pulp.desktop_profile) pulp.puts("grove: painted\n");
}
export fn _start() callconv(.c) noreturn {
    const win = libpeel.createWindow("Welcome", 430, 382, 754, 112) catch pulp.exit(1);
    _ = ui.setTheme(win.theme);
    var pointer: ui.Pointer = .{};
    prepare(&win);
    paint(&win, pointer, null);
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
                    paint(&win, pointer, null);
                }
                continue;
            }
            if (m.opcode != libpeel.proto.Op.input or m.len < @sizeOf(libpeel.proto.Input)) continue;
            const ev: *align(1) const libpeel.proto.Input = @ptrCast(&buf);
            if (ev.kind != pulp.EV_MOUSE) continue;
            const old = pointer;
            const action = pointer.update(ev.x, ev.y, ev.code, &targets);
            dirty = dirty or pointer.visualChanged(old);
            if (action >= 1 and action <= 3) {
                const index: u32 = ([_]u32{ 4, 1, 2 })[action - 1];
                _ = pulp.portSend(win.server, libpeel.proto.Op.launch_app, @import("std").mem.asBytes(&index)) catch {};
            } else if (action == 4 or action == 5) {
                const panel: u32 = if (action == 4) 6 else 5;
                _ = pulp.portSend(win.server, libpeel.proto.Op.desktop_panel, @import("std").mem.asBytes(&panel)) catch {};
            } else if (action == 6 or action == 7) {
                const index: u32 = if (action == 6) 5 else 3;
                _ = pulp.portSend(win.server, libpeel.proto.Op.launch_app, @import("std").mem.asBytes(&index)) catch {};
            }
        }
        if (dirty and pointer.visualChanged(previous)) paint(&win, pointer, previous);
        pulp.sleepMs(16);
    }
}
