//! The shape of every corner on the screen.
//!
//! A panel's corner is not a quarter circle: where a straight side meets a
//! circle the curvature jumps, and the eye sees a kink. These corners are
//! superellipse quadrants (u^3 + v^3 = 1), which start to turn earlier and
//! turn gradually, as on a well-made case. Pills and circles stay circles.
//!
//! Each pixel's coverage is counted from 8 x 8 points inside it, once for
//! each size, and kept: drawing looks the answer up.
const Table = struct { extent: i32, offset: u32 };
const POOL = 220_000;
var pool: [POOL]u8 = undefined;
var used: u32 = 0;
/// By radius in pixels (panels) and by diameter in pixels (circles).
var panels: [97]?Table = [_]?Table{null} ** 97;
var circles: [257]?Table = [_]?Table{null} ** 257;

/// How far along each side a corner of `radius` pixels reaches: this far, the
/// corner cuts off as much as a circle of that radius would.
pub fn extentOf(radius: i32) i32 {
    return @divTrunc(radius * 142 + 50, 100);
}

/// One rounded rectangle in physical pixels: [x0, x1) by [y0, y1).
pub const Shape = struct {
    x0: i32,
    y0: i32,
    x1: i32,
    y1: i32,
    /// The corner squares are this many pixels wide and high.
    e: i32 = 0,
    table: ?[*]const u8 = null,

    pub fn init(x0: i32, y0: i32, x1: i32, y1: i32, radius: i32) Shape {
        var s = Shape{ .x0 = x0, .y0 = y0, .x1 = x1, .y1 = y1 };
        const least = @min(x1 - x0, y1 - y0);
        if (radius <= 0 or least <= 1) return s;
        if (radius * 2 >= least - 1) {
            // A pill or a circle.
            if (least >= circles.len) return s.panel(@divTrunc(least, 2), least);
            const d: usize = @intCast(least);
            if (circles[d] == null) circles[d] = build(@divTrunc(least + 1, 2), least);
            const t = circles[d] orelse return s;
            s.e = t.extent;
            s.table = pool[t.offset..].ptr;
            return s;
        }
        return s.panel(radius, least);
    }

    fn panel(self: Shape, radius_in: i32, least: i32) Shape {
        var s = self;
        // A corner may not pass the middle of the side.
        var radius = @min(radius_in, @as(i32, panels.len) - 1);
        while (radius > 1 and extentOf(radius) * 2 > least) radius -= 1;
        const r: usize = @intCast(radius);
        if (panels[r] == null) panels[r] = build(extentOf(radius), 0);
        const t = panels[r] orelse return s;
        s.e = t.extent;
        s.table = pool[t.offset..].ptr;
        return s;
    }

    /// Square off the bottom corners (a title bar over a body).
    pub fn topOnly(self: Shape) Shape {
        var s = self;
        s.y1 += s.e;
        return s;
    }

    /// Distance to the nearer of the top and bottom edges, for coverage().
    pub inline fn row(self: Shape, y: i32) i32 {
        return @min(y - self.y0, self.y1 - 1 - y);
    }

    /// 0 to 255: how much of pixel (x, y) is inside.
    pub inline fn coverage(self: Shape, x: i32, y: i32) u8 {
        const j = self.row(y);
        const i = @min(x - self.x0, self.x1 - 1 - x);
        if (i < 0 or j < 0) return 0;
        if (i >= self.e or j >= self.e) return 255;
        return self.table.?[@intCast(j * self.e + i)];
    }
};

/// `diameter` 0: a superellipse corner; otherwise a circle's quadrant.
fn build(extent: i32, diameter: i32) ?Table {
    const size: u32 = @intCast(extent * extent);
    if (used + size > POOL) return null;
    const at = used;
    used += size;
    const n: i64 = if (diameter > 0) diameter * 8 else extent * 16;
    const limit = if (diameter > 0) n * n else n * n * n;
    for (0..@intCast(extent)) |j| for (0..@intCast(extent)) |i| {
        var inside: u32 = 0;
        for (0..8) |sy| for (0..8) |sx| {
            const u = @max(0, n - @as(i64, @intCast(i * 16 + sx * 2 + 1)));
            const v = @max(0, n - @as(i64, @intCast(j * 16 + sy * 2 + 1)));
            const sum = if (diameter > 0) u * u + v * v else u * u * u + v * v * v;
            inside += @intFromBool(sum <= limit);
        };
        pool[at + j * @as(usize, @intCast(extent)) + i] = @intCast((inside * 255 + 32) / 64);
    };
    return .{ .extent = extent, .offset = at };
}

const std = @import("std");

test "corners are symmetric, smooth and cut off what a circle would" {
    for ([_]i32{ 4, 12, 20, 32, 40 }) |r| {
        const s = Shape.init(0, 0, 400, 300, r);
        try std.testing.expectEqual(extentOf(r), s.e);
        var missing: i64 = 0;
        for (0..@intCast(s.e)) |y| {
            var last: u8 = 0;
            for (0..@intCast(s.e)) |x| {
                const c = s.coverage(@intCast(x), @intCast(y));
                try std.testing.expectEqual(c, s.coverage(@intCast(y), @intCast(x)));
                try std.testing.expectEqual(c, s.coverage(399 - @as(i32, @intCast(x)), 299 - @as(i32, @intCast(y))));
                try std.testing.expect(c >= last); // grows towards the middle
                last = c;
                missing += 255 - @as(i64, c);
            }
        }
        // On the diagonal it passes where the circle's does, within a pixel.
        const circle_cut: i64 = @divTrunc(@as(i64, r) * 2929, 1000); // tenths
        var diagonal: i32 = 0;
        while (s.coverage(diagonal, diagonal) < 128) diagonal += 1;
        try std.testing.expect(@abs(@as(i64, diagonal) * 10 - circle_cut) <= 12);
        try std.testing.expect(missing > 0);
    }
}

test "circles are round for odd and even sizes, pills have full ends" {
    for ([_]i32{ 7, 12, 24, 25, 26, 50 }) |d| {
        const s = Shape.init(0, 0, d, d, @divTrunc(d + 1, 2));
        var area: i64 = 0;
        for (0..@intCast(d)) |y| for (0..@intCast(d)) |x| {
            area += s.coverage(@intCast(x), @intCast(y));
        };
        // pi/4 of the square, within 1.5%.
        const expected = @divTrunc(@as(i64, d) * d * 255 * 7854, 10000);
        try std.testing.expect(@abs(area - expected) * 1000 < expected * 15);
    }
    const pill = Shape.init(0, 0, 100, 20, 10);
    try std.testing.expectEqual(@as(u8, 255), pill.coverage(50, 0));
    try std.testing.expectEqual(@as(u8, 0), pill.coverage(0, 0));
    try std.testing.expectEqual(@as(u8, 255), pill.coverage(0, 9) | pill.coverage(1, 9));
}

test "small, square and tiny shapes are safe" {
    try std.testing.expectEqual(@as(u8, 255), Shape.init(3, 3, 9, 9, 0).coverage(3, 3));
    try std.testing.expectEqual(@as(u8, 0), Shape.init(3, 3, 9, 9, 0).coverage(9, 3));
    try std.testing.expectEqual(@as(u8, 255), Shape.init(0, 0, 1, 1, 5).coverage(0, 0));
    const tight = Shape.init(0, 0, 30, 30, 12); // 1.42 x 12 is over half
    try std.testing.expect(tight.e * 2 <= 30);
}
