//! Text for the desktop: Inter in a few sizes and weights, and JetBrains
//! Mono for the terminal, as coverage pictures baked at the exact size they
//! are shown (tools/fontconv/desktop_font.py). No allocation. The font data
//! is under the SIL OFL 1.1 (assets/fonts/OFL-Inter.txt).
//!
//! The pen moves in 1/64 of a physical pixel and uses the font's own pair
//! spacing; only the finished letter is placed on a pixel. Rounding each
//! letter to a whole point is what makes text look uneven.
const data = @embedFile("inter-atlas.bin");
const mono = @embedFile("mono-atlas.bin");

/// Text styles: what the `style` arguments below take.
pub const body: i32 = 1; // 13 points
pub const heading: i32 = 2; // 24, bold
pub const large: i32 = 3; // 36
pub const hero: i32 = 4; // 64, the lock screen's clock
pub const strong: i32 = 5; // 13, bold: window titles, names
pub const small: i32 = 6; // 11: captions
pub const title: i32 = 7; // 17, bold: a pane's title
pub const small_strong: i32 = 8; // 11, bold: section labels
pub const menu: i32 = 9; // 13, medium: the menu bar
const STYLES = 9;
const POINTS = [STYLES]i32{ 13, 24, 36, 64, 13, 11, 17, 11, 13 };
/// From the `y` a caller gives to the baseline, in tenths of a point. Styles
/// of one line of text share it, so they can stand side by side.
const BASELINE = [STYLES]i32{ 85, 168, 252, 400, 85, 85, 120, 85, 85 };
const KERNING = STYLES * 2 * 95 * 12;

pub const Glyph = struct {
    pixels: []const u8,
    width: i32,
    height: i32,
    /// From the pen and the baseline, in physical pixels.
    left: i32,
    top: i32,
    /// In 1/64 of a physical pixel.
    advance: i32,
};

fn index(c: u8) usize {
    return if (c >= 32 and c <= 126) c - 32 else '?' - 32;
}
fn styleIndex(style: i32) usize {
    return @intCast(@max(1, @min(STYLES, style)) - 1);
}
fn entry(atlas: []const u8, table: usize, c: u8) Glyph {
    const p = (table * 95 + index(c)) * 12;
    const offset = @as(usize, atlas[p]) | (@as(usize, atlas[p + 1]) << 8) | (@as(usize, atlas[p + 2]) << 16) | (@as(usize, atlas[p + 3]) << 24);
    const w: usize = atlas[p + 4];
    const h: usize = atlas[p + 5];
    return .{
        .pixels = atlas[offset..][0 .. w * h],
        .width = @intCast(w),
        .height = @intCast(h),
        .left = @as(i8, @bitCast(atlas[p + 6])),
        .top = @as(i8, @bitCast(atlas[p + 7])),
        .advance = @as(i32, atlas[p + 8]) | (@as(i32, atlas[p + 9]) << 8),
    };
}
fn glyphOf(style: i32, backing: i32, c: u8) Glyph {
    return entry(data, styleIndex(style) * 2 + @as(usize, if (backing > 1) 1 else 0), c);
}
/// The font's pair spacing, in 1/64 of a physical pixel.
fn kern(style: i32, backing: i32, left: u8, right: u8) i32 {
    // A space keeps its width: tightened ones run short words together.
    if (left == ' ' or right == ' ') return 0;
    const s = styleIndex(style);
    const k: i32 = @as(i8, @bitCast(data[KERNING + (s * 95 + index(left)) * 95 + index(right)]));
    return @divFloor(k * POINTS[s] * backing + 4, 8);
}

pub fn blend(bg: u32, fg: u32, alpha: u8) u32 {
    const a: u32 = alpha;
    var color: u32 = 0;
    inline for (.{ 0, 8, 16 }) |shift| {
        color |= (((bg >> shift & 255) * (255 - a) + (fg >> shift & 255) * a + 127) / 255) << shift;
    }
    return color;
}

/// Draw text with its line starting at point (x, y).
pub fn drawText(target: anytype, str: []const u8, x: i32, y: i32, style: i32, color: u32) void {
    const backing = target.scale;
    const base = y * backing + @divTrunc(BASELINE[styleIndex(style)] * backing + 5, 10);
    var pen = x * backing * 64;
    for (str, 0..) |c, i| {
        if (i > 0) pen += kern(style, backing, str[i - 1], c);
        const g = glyphOf(style, backing, c);
        paint(target, g, ((pen + 32) >> 6) + g.left, base + g.top, color);
        pen += g.advance;
    }
}
pub fn drawChar(target: anytype, c: u8, x: i32, y: i32, style: i32, color: u32) void {
    drawText(target, &.{c}, x, y, style, color);
}

/// The width of text in whole points, rounded up. Measured at 2x, so a
/// layout is the same on every screen.
pub fn textWidth(str: []const u8, style: i32) i32 {
    var pen: i32 = 0;
    for (str, 0..) |c, i| {
        if (i > 0) pen += kern(style, 2, str[i - 1], c);
        pen += glyphOf(style, 2, c).advance;
    }
    return @divTrunc(pen + 127, 128);
}

pub fn drawMenu(target: anytype, str: []const u8, x: i32, y: i32, color: u32) void {
    drawText(target, str, x, y, menu, color);
}
pub fn menuWidth(str: []const u8, backing: i32) i32 {
    _ = backing;
    return textWidth(str, menu);
}

/// One character of the terminal's grid.
pub fn drawMono(target: anytype, c: u8, x: i32, y: i32, color: u32) void {
    const backing = target.scale;
    const g = entry(mono, if (backing > 1) 1 else 0, c);
    paint(target, g, x * backing + g.left, y * backing + @divTrunc(85 * backing + 5, 10) + g.top, color);
}

fn paint(target: anytype, g: Glyph, origin_x: i32, origin_y: i32, color: u32) void {
    const backing = target.scale;
    var left: i32 = 0;
    var top: i32 = 0;
    var right = target.width * backing;
    var bottom = target.height * backing;
    if (@hasField(@TypeOf(target.*), "clip")) {
        // Surface's default unbounded logical clip is 1<<30. Clamp before
        // backing-scale multiplication; Retina must not overflow that sentinel.
        left = @min(target.width, @max(0, target.clip.x)) * backing;
        top = @min(target.height, @max(0, target.clip.y)) * backing;
        right = @as(i32, @intCast(@max(0, @min(@as(i64, target.width), @as(i64, target.clip.x) + target.clip.w)))) * backing;
        bottom = @as(i32, @intCast(@max(0, @min(@as(i64, target.height), @as(i64, target.clip.y) + target.clip.h)))) * backing;
    }
    const row_end = @min(g.height, bottom - origin_y);
    const col_end = @min(g.width, right - origin_x);
    var row = @max(0, top - origin_y);
    while (row < row_end) : (row += 1) {
        const yy = origin_y + row;
        var col = @max(0, left - origin_x);
        while (col < col_end) : (col += 1) {
            const xx = origin_x + col;
            const a = g.pixels[@intCast(row * g.width + col)];
            if (a == 0) continue;
            target.putPhysical(xx, yy, blend(target.getPhysical(xx, yy), color, a));
        }
    }
}

const std = @import("std");

test "pairs are kerned and widths keep fractions of a pixel" {
    try std.testing.expect(kern(menu, 2, 'A', 'V') < 0);
    try std.testing.expect(textWidth("AV", body) < textWidth("A", body) + textWidth("V", body) + 1);
    var fractions = false;
    for ("Orange OS Text Editor") |c| fractions = fractions or @mod(glyphOf(body, 2, c).advance, 64) != 0;
    try std.testing.expect(fractions);
    try std.testing.expectEqual(@as(i32, 0), textWidth("", body));
    try std.testing.expectEqual(textWidth("?", body), textWidth("\x01", body));
    // A word is as wide as its letters, not as its letters each rounded up.
    try std.testing.expect(textWidth("iiiiiiiiii", body) < textWidth("i", body) * 10);
    try std.testing.expect(textWidth("Wed 23 Sep 12:59:59 PM", menu) < 170);
    // Every style exists, and the strong one is wider than the plain one.
    for (1..STYLES + 1) |style| try std.testing.expect(textWidth("Orange", @intCast(style)) > 20);
    try std.testing.expect(textWidth("Documents", strong) > textWidth("Documents", body));
}

test "glyph clipping preserves pixels and skips off-damage reads" {
    const Target = struct {
        const Self = @This();
        width: i32 = 80,
        height: i32 = 40,
        scale: i32,
        pixels: [80 * 40 * 4]u32 = [_]u32{0x223344} ** (80 * 40 * 4),
        reads: usize = 0,
        clip: struct { x: i32, y: i32, w: i32, h: i32 } = .{ .x = 0, .y = 0, .w = 1 << 30, .h = 1 << 30 },
        pub fn getPhysical(self: *Self, x: i32, y: i32) u32 {
            self.reads += 1;
            return self.pixels[@intCast(y * self.width * self.scale + x)];
        }
        pub fn putPhysical(self: *Self, x: i32, y: i32, color: u32) void {
            self.pixels[@intCast(y * self.width * self.scale + x)] = color;
        }
    };
    for ([_]i32{ 1, 2 }) |backing| for ([_]i32{ heading, menu, body }) |style| {
        var target = Target{ .scale = backing };
        drawText(&target, "September", 1, 8, style, 0xFFFFFF);
        const expected = target.pixels;
        target = .{ .scale = backing };
        target.clip = .{ .x = 7, .y = 11, .w = 11, .h = 8 };
        drawText(&target, "September", 1, 8, style, 0xFFFFFF);
        var painted: usize = 0;
        for (0..@intCast(40 * backing)) |y| for (0..@intCast(80 * backing)) |x| {
            const inside = x >= 7 * backing and x < 18 * backing and y >= 11 * backing and y < 19 * backing;
            const at = y * @as(usize, @intCast(80 * backing)) + x;
            try std.testing.expectEqual(if (inside) expected[at] else @as(u32, 0x223344), target.pixels[at]);
            painted += @intFromBool(target.pixels[at] != 0x223344);
        };
        try std.testing.expect(painted > 20);
        target.reads = 0;
        drawText(&target, "Outside damage", 100, 100, style, 0xFFFFFF);
        try std.testing.expectEqual(@as(usize, 0), target.reads);
    };
}
