//! Peel's software renderer.
//!
//! Everything is a CPU store into a 32-bit ARGB buffer. No GPU is involved and
//! A 1280x800 logical desktop at 2x has a 16 MB backing buffer. Damage
//! tracking keeps most updates small; frosted surfaces expand their damage.

pub const curve = @import("curve.zig");

pub const Color = u32;

/// Exact changed pixels, rounded out to logical coordinates for IPC damage.
pub fn changedPixelBounds(before: []const u32, after: []const u32, stride: i32, scale: i32) Rect {
    std.debug.assert(before.len == after.len and stride > 0 and scale > 0);
    const width: usize = @intCast(stride);
    std.debug.assert(before.len % width == 0);
    var left = width;
    var right: usize = 0;
    var top = before.len / width;
    var bottom: usize = 0;
    for (0..before.len / width) |row| {
        const a = before[row * width ..][0..width];
        const b = after[row * width ..][0..width];
        if (std.mem.eql(u32, a, b)) continue;
        top = @min(top, row);
        bottom = row + 1;
        for (a, b, 0..) |old, new, col| if (old != new) {
            left = @min(left, col);
            right = @max(right, col + 1);
        };
    }
    if (right == 0) return .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    const x = @divTrunc(@as(i32, @intCast(left)), scale);
    const y = @divTrunc(@as(i32, @intCast(top)), scale);
    return .{ .x = x, .y = y, .w = @divTrunc(@as(i32, @intCast(right)) + scale - 1, scale) - x, .h = @divTrunc(@as(i32, @intCast(bottom)) + scale - 1, scale) - y };
}

test "changed pixels cover first last and odd backing coordinates" {
    const before = [_]u32{0} ** 64;
    var after = before;
    try std.testing.expect(changedPixelBounds(&before, &after, 8, 2).isEmpty());
    after[3 * 8 + 5] = 1;
    try std.testing.expectEqualDeep(Rect{ .x = 2, .y = 1, .w = 1, .h = 1 }, changedPixelBounds(&before, &after, 8, 2));
    after[0] = 1;
    after[63] = 1;
    try std.testing.expectEqualDeep(Rect{ .x = 0, .y = 0, .w = 4, .h = 4 }, changedPixelBounds(&before, &after, 8, 2));
}

/// Exact backdrop/result cache for a stable frosted surface. Fixed storage;
/// partial clips and oversized surfaces fall back to normal rendering. Compare
/// every source pixel, not a lossy hash: windows/palette changes cannot leave
/// stale glass. Call only after reconstructing the underlying scene.
pub fn FrostCache(comptime capacity: usize) type {
    return struct {
        before: [capacity]u32 = undefined,
        after: [capacity]u32 = undefined,
        valid: bool = false,
        key: Key = undefined,
        hits: usize = 0,
        /// Trusted compositor-only hint; all changed backdrop pixels must be
        /// inside it. Null performs the full exact comparison.
        source_damage: ?Rect = null,
        last_damage: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
        const Key = struct { rect: Rect, bounds: Rect, scale: i32, radius: i32, tint: Color, opacity: u8, shadow: bool };

        pub fn paint(self: *@This(), s: *const Surface, r: Rect, radius: i32, tint: Color, opacity: u8) void {
            self.paintImpl(s, r, radius, tint, opacity, false);
        }

        pub fn paintShadowed(self: *@This(), s: *const Surface, r: Rect, radius: i32, tint: Color, opacity: u8) void {
            self.paintImpl(s, r, radius, tint, opacity, true);
        }

        fn render(s: *const Surface, r: Rect, radius: i32, tint: Color, opacity: u8, shadow: bool) void {
            if (shadow) paintShadow(s, r, SHADOW_PANEL, radius);
            s.frost(r, radius, tint, opacity);
        }

        fn paintImpl(self: *@This(), s: *const Surface, r: Rect, radius: i32, tint: Color, opacity: u8, shadow: bool) void {
            const extent = if (shadow) shadowExtent(r) else r;
            const bounds = Rect.intersect(extent, .{ .x = 0, .y = 0, .w = s.width, .h = s.height });
            const area = s.clipped(extent);
            self.last_damage = area;
            if (area.isEmpty()) return;
            const width: usize = @intCast(area.w * s.scale);
            const height: usize = @intCast(area.h * s.scale);
            if (!std.meta.eql(area, bounds) or width * height > capacity) {
                render(s, r, radius, tint, opacity, shadow);
                return;
            }
            const key = Key{ .rect = r, .bounds = bounds, .scale = s.scale, .radius = radius, .tint = tint, .opacity = opacity, .shadow = shadow };
            const same_key = self.valid and std.meta.eql(self.key, key);
            var matches = same_key;
            var min_x: usize = width;
            var min_y: usize = height;
            var max_x: usize = 0;
            var max_y: usize = 0;
            const scan = if (same_key and !shadow and self.source_damage != null) Rect.intersect(area, self.source_damage.?) else area;
            const scan_left: usize = if (scan.isEmpty()) 0 else @intCast((scan.x - area.x) * s.scale);
            const scan_width: usize = if (scan.isEmpty()) 0 else @intCast(scan.w * s.scale);
            const scan_top: usize = if (scan.isEmpty()) 0 else @intCast((scan.y - area.y) * s.scale);
            const scan_height: usize = if (scan.isEmpty()) 0 else @intCast(scan.h * s.scale);
            for (scan_top..scan_top + scan_height) |row| {
                const start: usize = @as(usize, @intCast((area.y * s.scale + @as(i32, @intCast(row))) * s.stride + area.x * s.scale)) + scan_left;
                const source = s.pixels[start..][0..scan_width];
                const saved = self.before[row * width + scan_left ..][0..scan_width];
                if (same_key and !std.mem.eql(u32, source, saved)) {
                    matches = false;
                    min_y = @min(min_y, row);
                    max_y = row;
                    if (!shadow) for (source, saved, 0..) |now, old, col| {
                        if (now != old) {
                            min_x = @min(min_x, col + scan_left);
                            max_x = @max(max_x, col + scan_left);
                        }
                    };
                }
                @memcpy(saved, source);
            }
            var dirty = area;
            if (same_key and !matches and !shadow) {
                // Two radius-3 separable blur passes have radius 6 cells.
                // Include downsample/bilinear support and AA/backdrop pixels.
                // Samples still come from the FULL fresh source, never cached
                // glass. Only reconstruction/publication is restricted.
                const step = @max(4, @max(@divTrunc(bounds.w + FROST_W - 1, FROST_W), @divTrunc(bounds.h + FROST_H - 1, FROST_H)));
                const pad = step * 8;
                const x = area.x + @divTrunc(@as(i32, @intCast(min_x)), s.scale);
                const y = area.y + @divTrunc(@as(i32, @intCast(min_y)), s.scale);
                const right = area.x + @divTrunc(@as(i32, @intCast(max_x)), s.scale) + 1;
                const bottom = area.y + @divTrunc(@as(i32, @intCast(max_y)), s.scale) + 1;
                dirty = Rect.intersect(area, .{ .x = x - pad, .y = y - pad, .w = right - x + pad * 2, .h = bottom - y + pad * 2 });
            }
            if (!matches) {
                var clipped = s.*;
                clipped.setClip(dirty);
                render(&clipped, r, radius, tint, opacity, shadow);
            }
            self.last_damage = if (matches) .{ .x = 0, .y = 0, .w = 0, .h = 0 } else dirty;
            for (0..height) |row| {
                const start: usize = @intCast((area.y * s.scale + @as(i32, @intCast(row))) * s.stride + area.x * s.scale);
                const target = s.pixels[start..][0..width];
                const saved = self.after[row * width ..][0..width];
                const y = area.y * s.scale + @as(i32, @intCast(row));
                if (matches or y < dirty.y * s.scale or y >= dirty.bottom() * s.scale) {
                    @memcpy(target, saved);
                } else {
                    const left: usize = @intCast((dirty.x - area.x) * s.scale);
                    const right: usize = @intCast((dirty.right() - area.x) * s.scale);
                    @memcpy(target[0..left], saved[0..left]);
                    @memcpy(saved[left..right], target[left..right]);
                    @memcpy(target[right..], saved[right..]);
                }
            }
            if (matches) self.hits +%= 1;
            self.key = key;
            self.valid = true;
        }
    };
}

// ── Shadows ───────────────────────────────────────────────────────────────
// Two soft layers, as light makes them: a wide faint one that says how high a
// surface floats, and a tight one where it meets what is below. Each layer is
// a blurred rectangle, which is the product of one curve along x and one
// along y, so a whole shadow costs two small tables and one multiplication a
// pixel, at any size and softness.

pub const ShadowLayer = struct { blur: i32, dy: i32, strength: u32 };
pub const Shadow = struct {
    wide: ShadowLayer,
    tight: ShadowLayer,

    /// Everything the shadow touches.
    pub fn extent(self: Shadow, r: Rect) Rect {
        const top = @max(self.wide.blur - self.wide.dy, self.tight.blur - self.tight.dy);
        const bottom = @max(self.wide.blur + self.wide.dy, self.tight.blur + self.tight.dy);
        const side = @max(self.wide.blur, self.tight.blur);
        return .{ .x = r.x - side, .y = r.y - top, .w = r.w + side * 2, .h = r.h + top + bottom };
    }
};
/// The window in front, the windows behind it, and menus, panels and the dock.
pub const SHADOW_FRONT = Shadow{ .wide = .{ .blur = 34, .dy = 16, .strength = 100 }, .tight = .{ .blur = 6, .dy = 2, .strength = 62 } };
pub const SHADOW_BACK = Shadow{ .wide = .{ .blur = 22, .dy = 8, .strength = 58 }, .tight = .{ .blur = 4, .dy = 1, .strength = 44 } };
pub const SHADOW_PANEL = Shadow{ .wide = .{ .blur = 24, .dy = 10, .strength = 72 }, .tight = .{ .blur = 4, .dy = 1, .strength = 44 } };

pub fn shadowExtent(r: Rect) Rect {
    return SHADOW_PANEL.extent(r);
}
/// Large enough for a window in front or behind.
pub fn windowShadowExtent(r: Rect) Rect {
    return SHADOW_FRONT.extent(r);
}

/// The running sum of a bell curve, 0 to 32768 over 256 steps, ending
/// exactly at both so a shadow has no visible outer line.
const FADE = fade: {
    @setEvalBranchQuota(20_000);
    var sums: [257]f64 = undefined;
    var sum: f64 = 0;
    for (0..257) |i| {
        const x = (@as(f64, @floatFromInt(i)) - 128.0) / 128.0;
        // (1 - x^2)^3: bell shaped, and zero with its slope at the ends.
        const bell = (1 - x * x) * (1 - x * x) * (1 - x * x);
        sum += bell;
        sums[i] = sum;
    }
    var out: [257]u32 = undefined;
    for (0..257) |i| out[i] = @intFromFloat(sums[i] / sum * 32768.0);
    break :fade out;
};
/// How dark at `d` half-pixels inside an edge blurred over +-`blur` pixels.
fn fade(d2: i32, blur: i32) u32 {
    const t = @divTrunc((d2 + blur * 2) * 64, @max(1, blur));
    return FADE[@intCast(@max(0, @min(256, t)))];
}
fn across(at: i32, from: i32, to: i32, blur: i32) u32 {
    return (fade((at - from) * 2 + 1, blur) * fade((to - at) * 2 - 1, blur)) >> 15;
}
var shadow_columns: [2][4096]u32 = undefined;
// An ordered 4 x 4 pattern added before rounding: without it a wide shadow on
// a plain surface shows steps.
const DITHER = [4][4]u32{ .{ 0, 8, 2, 10 }, .{ 12, 4, 14, 6 }, .{ 3, 11, 1, 9 }, .{ 15, 7, 13, 5 } };

pub fn windowShadow(s: *const Surface, r: Rect, active: bool) void {
    paintShadow(s, r, if (active) SHADOW_FRONT else SHADOW_BACK, 14);
}

/// How dark at physical pixel (x, y) below a rounded rectangle: the same
/// fade, by the distance from its rounded outline. For a blur smaller than
/// the corners, whose shadow would otherwise show a square corner.
fn belowRounded(x: i32, y: i32, left: i32, top: i32, right: i32, bottom: i32, radius: i32, blur: i32) u32 {
    const ix = @min(x * 2 + 1 - left * 2, right * 2 - x * 2 - 1); // half pixels inside
    const iy = @min(y * 2 + 1 - top * 2, bottom * 2 - y * 2 - 1);
    const dx = radius * 2 - ix;
    const dy = radius * 2 - iy;
    if (dx <= 0 or dy <= 0) return fade(@min(ix, iy), blur);
    return fade(radius * 2 - @as(i32, @intCast(std.math.sqrt(@as(u32, @intCast(dx * dx + dy * dy))))), blur);
}

/// The shadow of `r`, a surface with corners of `radius`. Nothing is painted
/// under it except near the corners, where it lets the shadow show.
pub fn paintShadow(s: *const Surface, r: Rect, shadow: Shadow, radius: i32) void {
    const corner = curve.extentOf(radius) + 1;
    const area = s.clipped(shadow.extent(r));
    if (area.isEmpty() or area.w * s.scale > shadow_columns[0].len) return;
    const sc = s.scale;
    const layers = [2]ShadowLayer{ shadow.wide, shadow.tight };
    const round = [2]bool{ layers[0].blur < radius * 2, layers[1].blur < radius * 2 };
    for (layers, 0..) |l, n| for (0..@intCast(area.w * sc)) |i| {
        shadow_columns[n][i] = across(area.x * sc + @as(i32, @intCast(i)), r.x * sc, r.right() * sc, l.blur * sc);
    };
    var y = area.y * sc;
    while (y < area.bottom() * sc) : (y += 1) {
        var rows: [2]u32 = undefined;
        for (layers, 0..) |l, n| rows[n] = (across(y, (r.y + l.dy) * sc, (r.bottom() + l.dy) * sc, l.blur * sc) * l.strength) / 255;
        if (rows[0] | rows[1] == 0) continue;
        const inside = y >= r.y * sc and y < r.bottom() * sc;
        const in_corner = y < (r.y + corner) * sc or y >= (r.bottom() - corner) * sc;
        const inset = if (in_corner) corner else 0;
        const skip_from = if (inside) (r.x + inset) * sc else std.math.maxInt(i32);
        const skip_to = (r.right() - inset) * sc;
        var x = area.x * sc;
        while (x < area.right() * sc) : (x += 1) {
            if (x >= skip_from and x < skip_to) {
                x = skip_to - 1;
                continue;
            }
            const i: usize = @intCast(x - area.x * sc);
            var ab: [2]u32 = undefined; // 0..65536
            const at_side = x < (r.x + corner) * sc or x >= (r.right() - corner) * sc;
            for (layers, 0..) |l, n| {
                // Only around the corners does the outline's curve matter.
                const near = round[n] and at_side and (y < (r.y + corner + l.dy) * sc or y >= (r.bottom() - corner) * sc);
                ab[n] = if (near)
                    (belowRounded(x, y, r.x * sc, (r.y + l.dy) * sc, r.right() * sc, (r.bottom() + l.dy) * sc, radius * sc, l.blur * sc) * l.strength / 255) * 2
                else
                    (shadow_columns[n][i] * rows[n]) >> 14;
            }
            const a = ab[0];
            const b = ab[1];
            const dark = a + b - @as(u32, @intCast((@as(u64, a) * b) >> 16));
            if (dark == 0) continue;
            const keep = 65536 - @min(65536, dark);
            const index: usize = @intCast(y * s.stride + x);
            const c = s.pixels[index];
            const d = DITHER[@intCast(y & 3)][@intCast(x & 3)] * 4096 + 2048;
            s.pixels[index] = ((((c >> 16) & 255) * keep + d) >> 16) << 16 | ((((c >> 8) & 255) * keep + d) >> 16) << 8 | (((c & 255) * keep + d) >> 16);
        }
    }
}

const std = @import("std");

test "a shadow is soft, symmetric, ends at its extent and respects damage" {
    var pixels: [240 * 240 * 4]u32 = undefined;
    for ([_]i32{ 1, 2 }) |scale| {
        @memset(&pixels, 0xFFFFFF);
        var s = Surface{ .pixels = &pixels, .width = 240, .height = 240, .stride = 240 * scale, .scale = scale };
        const r = Rect{ .x = 60, .y = 50, .w = 120, .h = 110 };
        windowShadow(&s, r, true);
        const extent = windowShadowExtent(r);
        // Outside the extent nothing changes, and just inside it is faint.
        for (0..@intCast(240 * scale)) |y| for (0..@intCast(240 * scale)) |x| {
            const px: i32 = @intCast(x);
            const py: i32 = @intCast(y);
            const c = s.getPhysical(px, py);
            if (!extent.contains(@divTrunc(px, scale), @divTrunc(py, scale))) try std.testing.expectEqual(@as(u32, 0xFFFFFF), c);
        };
        try std.testing.expect(s.getPhysical((r.x - 32) * scale, 120 * scale) & 255 > 250);
        // Darker towards the window, darkest below it, clear of it beside.
        const beside = s.getPhysical((r.x - 3) * scale, 120 * scale) & 255;
        const below = s.getPhysical(120 * scale, (r.bottom() + 2) * scale) & 255;
        const above = s.getPhysical(120 * scale, (r.y - 2) * scale) & 255;
        try std.testing.expect(below < above and beside < 250 and below > 90);
        try std.testing.expectEqual(@as(u32, 0xFFFFFF), s.getPhysical(120 * scale, 100 * scale));
        const whole = pixels;
        // Painted in pieces it is the same picture.
        @memset(&pixels, 0xFFFFFF);
        for ([_]Rect{ .{ .x = 0, .y = 0, .w = 97, .h = 240 }, .{ .x = 97, .y = 0, .w = 143, .h = 131 }, .{ .x = 97, .y = 131, .w = 143, .h = 109 } }) |part| {
            s.setClip(part);
            windowShadow(&s, r, true);
        }
        try std.testing.expectEqualSlices(u32, &whole, &pixels);
    }
}

pub const Rect = struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,

    pub fn right(self: Rect) i32 {
        return self.x + self.w;
    }
    pub fn bottom(self: Rect) i32 {
        return self.y + self.h;
    }

    pub fn isEmpty(self: Rect) bool {
        return self.w <= 0 or self.h <= 0;
    }

    pub fn contains(self: Rect, px: i32, py: i32) bool {
        return px >= self.x and px < self.right() and py >= self.y and py < self.bottom();
    }

    pub fn intersect(a: Rect, b: Rect) Rect {
        const x = @max(a.x, b.x);
        const y = @max(a.y, b.y);
        const r = @min(a.right(), b.right());
        const bo = @min(a.bottom(), b.bottom());
        return .{ .x = x, .y = y, .w = r - x, .h = bo - y };
    }

    /// Smallest rectangle covering both. Used to merge damage: several small
    /// dirty regions are cheaper to track as one slightly larger one than to
    /// maintain an exact region list.
    pub fn unionWith(a: Rect, b: Rect) Rect {
        if (a.isEmpty()) return b;
        if (b.isEmpty()) return a;
        const x = @min(a.x, b.x);
        const y = @min(a.y, b.y);
        const r = @max(a.right(), b.right());
        const bo = @max(a.bottom(), b.bottom());
        return .{ .x = x, .y = y, .w = r - x, .h = bo - y };
    }

    pub fn overlaps(a: Rect, b: Rect) bool {
        return !intersect(a, b).isEmpty();
    }
};

/// Bounded damage set. Distant menu-bar, window and dock updates must not
/// become one screen-sized bounding box. Overflow remains lossless.
pub const Damage = struct {
    rects: [24]Rect = undefined,
    count: usize = 0,
    pub fn add(self: *Damage, rect: Rect) void {
        if (rect.isEmpty()) return;
        var r = rect;
        var i: usize = 0;
        while (i < self.count) {
            if (Rect.overlaps(r, self.rects[i])) {
                r = Rect.unionWith(r, self.rects[i]);
                self.count -= 1;
                self.rects[i] = self.rects[self.count];
                i = 0;
            } else i += 1;
        }
        if (self.count == self.rects.len) {
            for (self.rects[0..self.count]) |old| r = Rect.unionWith(r, old);
            self.count = 0;
        }
        self.rects[self.count] = r;
        self.count += 1;
    }
};

test "damage retains distant rectangles and never loses overflow" {
    var d: Damage = .{};
    d.add(.{ .x = 0, .y = 0, .w = 100, .h = 10 });
    d.add(.{ .x = 0, .y = 700, .w = 100, .h = 10 });
    try std.testing.expectEqual(@as(usize, 2), d.count);
    d.add(.{ .x = 50, .y = 0, .w = 100, .h = 10 });
    try std.testing.expectEqual(@as(usize, 2), d.count);
    for (0..40) |i| d.add(.{ .x = @intCast(i * 10), .y = 400, .w = 2, .h = 2 });
    for (0..40) |i| {
        var covered = false;
        for (d.rects[0..d.count]) |r| covered = covered or r.contains(@intCast(i * 10), 400);
        try std.testing.expect(covered);
    }
}

pub const Surface = struct {
    pixels: [*]u32,
    width: i32,
    height: i32,
    /// Pixels per row, which may exceed width.
    stride: i32,
    /// Physical pixels per logical layout point.
    scale: i32 = 1,

    /// Every draw is clipped to this rectangle. The compositor sets it to the
    /// damage region for the frame, so a partial repaint cannot touch pixels
    /// outside the area it was asked to refresh.
    ///
    /// Without this, any unclipped fill - a window background, say - erases
    /// the whole window while only the damaged sliver gets redrawn on top.
    clip: Rect = .{ .x = 0, .y = 0, .w = 1 << 30, .h = 1 << 30 },

    pub fn setClip(self: *Surface, r: Rect) void {
        self.clip = r;
    }

    pub fn resetClip(self: *Surface) void {
        self.clip = .{ .x = 0, .y = 0, .w = self.width, .h = self.height };
    }

    fn clipped(self: *const Surface, r: Rect) Rect {
        const bounds = Rect{ .x = 0, .y = 0, .w = self.width, .h = self.height };
        return Rect.intersect(Rect.intersect(r, bounds), self.clip);
    }

    pub fn rgb(r: u8, g: u8, b: u8) Color {
        return (@as(u32, r) << 16) | (@as(u32, g) << 8) | @as(u32, b);
    }

    pub fn putPhysical(self: *const Surface, x: i32, y: i32, color: Color) void {
        if (x < 0 or y < 0 or x >= self.width * self.scale or y >= self.height * self.scale) return;
        if (!self.clip.contains(@divTrunc(x, self.scale), @divTrunc(y, self.scale))) return;
        self.pixels[@intCast(y * self.stride + x)] = color;
    }
    pub fn getPhysical(self: *const Surface, x: i32, y: i32) Color {
        if (x < 0 or y < 0 or x >= self.width * self.scale or y >= self.height * self.scale) return 0;
        return self.pixels[@intCast(y * self.stride + x)];
    }
    pub inline fn put(self: *const Surface, x: i32, y: i32, c: Color) void {
        self.fill(.{ .x = x, .y = y, .w = 1, .h = 1 }, c);
    }
    pub fn fill(self: *const Surface, r: Rect, c: Color) void {
        const area = self.clipped(r);
        if (area.isEmpty()) return;
        var y = area.y * self.scale;
        while (y < area.bottom() * self.scale) : (y += 1) {
            const begin: usize = @intCast(y * self.stride + area.x * self.scale);
            @memset(self.pixels[begin..][0..@intCast(area.w * self.scale)], c);
        }
    }
    /// The shape of `r` with rounded corners, in physical pixels.
    pub fn shapeOf(self: *const Surface, r: Rect, radius: i32) curve.Shape {
        const sc = self.scale;
        return curve.Shape.init(r.x * sc, r.y * sc, r.right() * sc, r.bottom() * sc, radius * sc);
    }

    /// A filled rectangle with smooth corners (curve.zig).
    pub fn rounded(self: *const Surface, r: Rect, radius: i32, color: Color, alpha: u8) void {
        self.paintShape(self.shapeOf(r, radius), color, alpha);
    }

    pub fn paintShape(self: *const Surface, shape: curve.Shape, color: Color, alpha: u8) void {
        const area = self.clippedPhysical(shape) orelse return;
        var y = area[1];
        while (y < area[3]) : (y += 1) {
            const begin: usize = @intCast(y * self.stride);
            const e = if (shape.row(y) < shape.e) shape.e else 0;
            var x = area[0];
            const middle = @min(area[2], shape.x1 - e);
            while (x < @min(area[2], shape.x0 + e)) : (x += 1) self.cover(begin + @as(usize, @intCast(x)), shape.coverage(x, y), color, alpha);
            if (x < middle) {
                const run = self.pixels[begin + @as(usize, @intCast(x)) ..][0..@intCast(middle - x)];
                if (alpha == 255) @memset(run, color) else for (run) |*p| {
                    p.* = lerp(p.*, color, alpha);
                }
                x = middle;
            }
            while (x < area[2]) : (x += 1) self.cover(begin + @as(usize, @intCast(x)), shape.coverage(x, y), color, alpha);
        }
    }

    inline fn cover(self: *const Surface, index: usize, coverage: u8, color: Color, alpha: u8) void {
        const a = (@as(u32, coverage) * alpha + 127) / 255;
        if (a == 0) return;
        self.pixels[index] = if (a == 255) color else lerp(self.pixels[index], color, @intCast(a));
    }

    /// The physical rectangle a shape may touch: x0, y0, x1, y1.
    fn clippedPhysical(self: *const Surface, shape: curve.Shape) ?[4]i32 {
        const sc = self.scale;
        const clip = self.clipped(.{ .x = 0, .y = 0, .w = self.width, .h = self.height });
        const out = [4]i32{ @max(shape.x0, clip.x * sc), @max(shape.y0, clip.y * sc), @min(shape.x1, clip.right() * sc), @min(shape.y1, clip.bottom() * sc) };
        return if (out[0] >= out[2] or out[1] >= out[3]) null else out;
    }

    /// A line of `pixels` physical pixels just inside the edge of `r`,
    /// `top` strong at the top fading to `bottom`: the light on a real edge.
    /// One pixel is the finest line a Retina screen has. `inset` moves it
    /// that many pixels inwards, for a lit line inside a dark one.
    pub fn edge(self: *const Surface, r: Rect, radius: i32, inset: i32, pixels: i32, color: Color, top: u8, bottom: u8) void {
        const at = self.shapeOf(r, radius);
        const outer = if (inset == 0) at else curve.Shape.init(at.x0 + inset, at.y0 + inset, at.x1 - inset, at.y1 - inset, radius * self.scale - inset);
        const inner = curve.Shape.init(outer.x0 + pixels, outer.y0 + pixels, outer.x1 - pixels, outer.y1 - pixels, radius * self.scale - inset - pixels);
        const area = self.clippedPhysical(outer) orelse return;
        const height = @max(1, outer.y1 - outer.y0 - 1);
        var y = area[1];
        while (y < area[3]) : (y += 1) {
            const t = @divTrunc((y - outer.y0) * 255, height);
            const alpha: u32 = @intCast(@divTrunc(@as(i32, top) * (255 - t) + @as(i32, bottom) * t, 255));
            if (alpha == 0) continue;
            // Away from the corners and the two flat lines only the ends count.
            const reach = if (outer.row(y) < @max(outer.e, pixels)) outer.x1 - outer.x0 else pixels;
            var x = area[0];
            while (x < area[2]) : (x += 1) {
                if (x - outer.x0 >= reach and outer.x1 - x > reach) {
                    x = outer.x1 - reach - 1;
                    continue;
                }
                const ring = @as(u32, outer.coverage(x, y)) -| inner.coverage(x, y);
                if (ring == 0) continue;
                const index: usize = @intCast(y * self.stride + x);
                self.pixels[index] = lerp(self.pixels[index], color, @intCast((ring * alpha + 127) / 255));
            }
        }
    }

    /// A horizontal or vertical line `pixels` physical pixels thick, placed
    /// at the top (or left) of its point. Separators look fine, not heavy.
    pub fn hairline(self: *const Surface, x: i32, y: i32, length: i32, vertical: bool, color: Color, alpha: u8) void {
        const sc = self.scale;
        const shape = curve.Shape{ .x0 = x * sc, .y0 = y * sc, .x1 = x * sc + (if (vertical) 1 else length * sc), .y1 = y * sc + (if (vertical) length * sc else 1) };
        self.paintShape(shape, color, alpha);
    }

    /// Real backdrop diffusion, followed by a translucent material tint.
    /// The caller must reconstruct the entire clipped-to-screen rectangle
    /// from underlying layers first. Sampling is clamped INSIDE that rectangle
    /// (no hidden halo); never sample last frame's already-composited glass.
    /// Scratch is process-local, bounded and reused by this single-threaded
    /// renderer. Two separable box passes approximate a soft Gaussian.
    pub fn frost(self: *const Surface, r: Rect, radius: i32, tint: Color, opacity: u8) void {
        self.frostImpl(r, radius, tint, opacity, false, true);
    }
    pub fn frostTop(self: *const Surface, r: Rect, radius: i32, tint: Color, opacity: u8) void {
        self.frostImpl(r, radius, tint, opacity, true, true);
    }
    fn frostImpl(self: *const Surface, r: Rect, radius: i32, tint: Color, opacity: u8, top_only: bool, fast: bool) void {
        const bounds = Rect.intersect(r, .{ .x = 0, .y = 0, .w = self.width, .h = self.height });
        const area = self.clipped(r);
        if (bounds.isEmpty() or area.isEmpty()) return;
        const step = @max(4, @max(@divTrunc(bounds.w + FROST_W - 1, FROST_W), @divTrunc(bounds.h + FROST_H - 1, FROST_H)));
        const width = @divTrunc(bounds.w + step - 1, step);
        const height = @divTrunc(bounds.h + step - 1, step);
        var y: i32 = 0;
        while (y < height) : (y += 1) {
            var x: i32 = 0;
            while (x < width) : (x += 1) {
                // Four taps average each downsample cell, avoiding single-pixel
                // aliasing when fine text or icons sit behind the glass.
                var red: u32 = 0;
                var green: u32 = 0;
                var blue: u32 = 0;
                for ([_]i32{ 1, 3 }) |dy| for ([_]i32{ 1, 3 }) |dx| {
                    const sx = @min(bounds.right() - 1, bounds.x + x * step + @divTrunc(dx * step, 4));
                    const sy = @min(bounds.bottom() - 1, bounds.y + y * step + @divTrunc(dy * step, 4));
                    const c = self.getPhysical(sx * self.scale, sy * self.scale);
                    red += (c >> 16) & 255;
                    green += (c >> 8) & 255;
                    blue += c & 255;
                };
                frost_a[@intCast(y * width + x)] = ((red / 4) << 16) | ((green / 4) << 8) | (blue / 4);
            }
        }
        for (0..2) |_| {
            blurPass(&frost_a, &frost_b, width, height, true);
            blurPass(&frost_b, &frost_a, width, height, false);
        }
        const sc = self.scale;
        const whole = self.shapeOf(r, radius);
        const shape = if (top_only) whole.topOnly() else whole;
        const cached = fast and area.w * sc <= frost_top.len;
        var last_y0: i32 = -1;
        y = area.y * sc;
        while (y < area.bottom() * sc) : (y += 1) {
            const fy = @max(0, @divTrunc((y - bounds.y * sc) * 256, step * sc) - 128);
            const y0 = @min(height - 1, fy >> 8);
            const y1 = @min(height - 1, y0 + 1);
            if (cached and y0 != last_y0) {
                var xx = area.x * sc;
                while (xx < area.right() * sc) : (xx += 1) {
                    const fx = @max(0, @divTrunc((xx - bounds.x * sc) * 256, step * sc) - 128);
                    const x0 = @min(width - 1, fx >> 8);
                    const x1 = @min(width - 1, x0 + 1);
                    const index: usize = @intCast(xx - area.x * sc);
                    frost_top[index] = lerp(frost_a[@intCast(y0 * width + x0)], frost_a[@intCast(y0 * width + x1)], @intCast(fx & 255));
                    frost_bottom[index] = lerp(frost_a[@intCast(y1 * width + x0)], frost_a[@intCast(y1 * width + x1)], @intCast(fx & 255));
                }
                last_y0 = y0;
            }
            var x = area.x * sc;
            while (x < area.right() * sc) : (x += 1) {
                const coverage = shape.coverage(x, y);
                if (coverage == 0) continue;
                const fx = @max(0, @divTrunc((x - bounds.x * sc) * 256, step * sc) - 128);
                const x0 = @min(width - 1, fx >> 8);
                const x1 = @min(width - 1, x0 + 1);
                const index: usize = @intCast(x - area.x * sc);
                const top = if (cached) frost_top[index] else lerp(frost_a[@intCast(y0 * width + x0)], frost_a[@intCast(y0 * width + x1)], @intCast(fx & 255));
                const bottom = if (cached) frost_bottom[index] else lerp(frost_a[@intCast(y1 * width + x0)], frost_a[@intCast(y1 * width + x1)], @intCast(fx & 255));
                const diffused = lerp(top, bottom, @intCast(fy & 255));
                const material = lerp(diffused, tint, opacity);
                // The loop is already confined to clipped physical bounds.
                const target: usize = @intCast(y * self.stride + x);
                self.pixels[target] = if (coverage == 255) material else lerp(self.pixels[target], material, coverage);
            }
        }
    }

    /// A true circle, 2 x radius + 1 points wide, around point (x, y).
    pub fn circle(self: *const Surface, x: i32, y: i32, radius: i32, color: Color) void {
        self.rounded(.{ .x = x - radius, .y = y - radius, .w = radius * 2 + 1, .h = radius * 2 + 1 }, radius + 1, color, 255);
    }

    pub fn line(self: *const Surface, x0: i32, y0: i32, x1: i32, y1: i32, color: Color) void {
        var x = x0 * self.scale;
        var y = y0 * self.scale;
        const dx: i32 = @intCast(@abs((x1 - x0) * self.scale));
        const dy: i32 = -@as(i32, @intCast(@abs((y1 - y0) * self.scale)));
        const sx: i32 = if (x0 < x1) 1 else -1;
        const sy: i32 = if (y0 < y1) 1 else -1;
        var err = dx + dy;
        while (true) {
            self.putPhysical(x, y, color);
            if (x == x1 * self.scale and y == y1 * self.scale) break;
            const e = 2 * err;
            if (e >= dy) {
                err += dy;
                x += sx;
            }
            if (e <= dx) {
                err += dx;
                y += sy;
            }
        }
    }

    /// Vertical gradient, for the wallpaper.
    pub fn gradient(self: *const Surface, r: Rect, top: Color, bottom: Color) void {
        const area = self.clipped(r);
        if (area.isEmpty() or r.h == 0) return;

        var y = area.y;
        while (y < area.bottom()) : (y += 1) {
            const t = @as(u32, @intCast(y - r.y)) * 255 / @as(u32, @intCast(@max(r.h, 1)));
            const c = lerp(top, bottom, @intCast(t));
            self.fill(.{ .x = area.x, .y = y, .w = area.w, .h = 1 }, c);
        }
    }

    pub fn outline(self: *const Surface, r: Rect, c: Color, thickness: i32) void {
        self.fill(.{ .x = r.x, .y = r.y, .w = r.w, .h = thickness }, c);
        self.fill(.{ .x = r.x, .y = r.bottom() - thickness, .w = r.w, .h = thickness }, c);
        self.fill(.{ .x = r.x, .y = r.y, .w = thickness, .h = r.h }, c);
        self.fill(.{ .x = r.right() - thickness, .y = r.y, .w = thickness, .h = r.h }, c);
    }

    /// Darken a region — a cheap stand-in for a real blurred drop shadow.
    pub fn shade(self: *const Surface, r: Rect, amount: u8) void {
        const area = self.clipped(r);
        if (area.isEmpty()) return;

        var y = area.y * self.scale;
        while (y < area.bottom() * self.scale) : (y += 1) {
            const row = @as(usize, @intCast(y * self.stride));
            var x = area.x * self.scale;
            while (x < area.right() * self.scale) : (x += 1) {
                const i = row + @as(usize, @intCast(x));
                self.pixels[i] = darken(self.pixels[i], amount);
            }
        }
    }
};

const FROST_W = 384;
const FROST_H = 256;
var frost_a: [FROST_W * FROST_H]u32 = undefined;
var frost_b: [FROST_W * FROST_H]u32 = undefined;
// Horizontal interpolation repeats for each row in a downsample cell. Keep
// exact rounded RGB results; no lower-resolution final surface or changed AA.
var frost_top: [4096]u32 = undefined;
var frost_bottom: [4096]u32 = undefined;

test "row-cached frost exactly matches scalar reconstruction" {
    var pixels: [96 * 80 * 4]u32 = undefined;
    for ([_]i32{ 1, 2 }) |scale| for ([_]bool{ false, true }) |top_only| for (0..3) |clip| {
        for (&pixels, 0..) |*p, i| p.* = @intCast((i * 71893) & 0xFFFFFF);
        const original = pixels;
        var s = Surface{ .pixels = &pixels, .width = 96, .height = 80, .stride = 96 * scale, .scale = scale };
        if (clip == 1) s.setClip(.{ .x = 7, .y = 8, .w = 60, .h = 42 });
        const r = Rect{ .x = if (clip == 2) -4 else 2, .y = 3, .w = 91, .h = 75 };
        s.frostImpl(r, 18, 0x22243D, 168, top_only, false);
        const expected = pixels;
        pixels = original;
        s.frostImpl(r, 18, 0x22243D, 168, top_only, true);
        try std.testing.expectEqualSlices(u32, &expected, &pixels);
    };
}

fn blurPass(src: []const u32, dst: []u32, width: i32, height: i32, horizontal: bool) void {
    const lines = if (horizontal) height else width;
    const length = if (horizontal) width else height;
    const step = if (horizontal) @as(i32, 1) else width;
    var line: i32 = 0;
    while (line < lines) : (line += 1) {
        const start = if (horizontal) line * width else line;
        var red: u32 = 0;
        var green: u32 = 0;
        var blue: u32 = 0;
        var delta: i32 = -3;
        while (delta <= 3) : (delta += 1) {
            const c = src[@intCast(start + @max(0, @min(length - 1, delta)) * step)];
            red += (c >> 16) & 255;
            green += (c >> 8) & 255;
            blue += c & 255;
        }
        var at: i32 = 0;
        while (at < length) : (at += 1) {
            dst[@intCast(start + at * step)] = ((red / 7) << 16) | ((green / 7) << 8) | (blue / 7);
            const old = src[@intCast(start + @max(0, at - 3) * step)];
            const new = src[@intCast(start + @min(length - 1, at + 4) * step)];
            red = red - ((old >> 16) & 255) + ((new >> 16) & 255);
            green = green - ((old >> 8) & 255) + ((new >> 8) & 255);
            blue = blue - (old & 255) + (new & 255);
        }
    }
}

test "rolling blur is exactly the seven-tap clamped convolution" {
    var source: [21 * 17]u32 = undefined;
    for (&source, 0..) |*p, i| p.* = @intCast((i * 18271) & 0xFFFFFF);
    var actual: [21 * 17]u32 = undefined;
    for ([_][2]i32{ .{ 1, 1 }, .{ 2, 3 }, .{ 21, 17 } }) |size| for ([_]bool{ false, true }) |horizontal| {
        blurPass(&source, &actual, size[0], size[1], horizontal);
        for (0..@intCast(size[0] * size[1])) |i| {
            const x = @mod(@as(i32, @intCast(i)), size[0]);
            const y = @divTrunc(@as(i32, @intCast(i)), size[0]);
            var red: u32 = 0;
            var green: u32 = 0;
            var blue: u32 = 0;
            var delta: i32 = -3;
            while (delta <= 3) : (delta += 1) {
                const sx = if (horizontal) std.math.clamp(x + delta, 0, size[0] - 1) else x;
                const sy = if (horizontal) y else std.math.clamp(y + delta, 0, size[1] - 1);
                const c = source[@intCast(sy * size[0] + sx)];
                red += (c >> 16) & 255;
                green += (c >> 8) & 255;
                blue += c & 255;
            }
            try std.testing.expectEqual(((red / 7) << 16) | ((green / 7) << 8) | (blue / 7), actual[i]);
        }
    };
}

/// Dependency closure helper: glass must be reconstructed in full whenever
/// any of its backdrop changes. Repeated by the compositor for stacked glass.
pub fn expandForGlass(damage: Rect, glass: Rect) Rect {
    return if (Rect.overlaps(damage, glass)) Rect.unionWith(damage, glass) else damage;
}

test "frost spreads backdrop edges and confines all writes to damage" {
    var pixels: [64 * 32]u32 = undefined;
    var s = Surface{ .pixels = &pixels, .width = 64, .height = 32, .stride = 64 };
    const full = Rect{ .x = 0, .y = 0, .w = 64, .h = 32 };
    s.fill(full, 0x101010);
    s.fill(.{ .x = 32, .y = 0, .w = 32, .h = 32 }, 0xF0F0F0);
    const original = pixels;
    s.setClip(.{ .x = 16, .y = 8, .w = 32, .h = 16 });
    s.frost(full, 0, 0, 0);
    try std.testing.expect(s.getPhysical(28, 16) > 0x101010);
    try std.testing.expect(s.getPhysical(36, 16) < 0xF0F0F0);
    for (0..32) |y| for (0..64) |x| {
        if (x < 16 or x >= 48 or y < 8 or y >= 24) try std.testing.expectEqual(original[y * 64 + x], pixels[y * 64 + x]);
    };
    const rendered = pixels;
    pixels = original; // reconstruct underlying layer, as Peel does
    s.frost(full, 0, 0, 0);
    try std.testing.expectEqualSlices(u32, &rendered, &pixels);
}

test "glass damage grows to its dependency and skips unrelated surfaces" {
    const glass = Rect{ .x = 10, .y = 10, .w = 100, .h = 30 };
    try std.testing.expectEqualDeep(glass, expandForGlass(.{ .x = 20, .y = 20, .w = 2, .h = 2 }, glass));
    const far = Rect{ .x = 200, .y = 200, .w = 5, .h = 5 };
    try std.testing.expectEqualDeep(far, expandForGlass(far, glass));
}

test "frost cache matches uncached pixels and invalidates changed backdrops" {
    var cache: FrostCache(1024) = .{};
    var pixels: [1024]u32 = undefined;
    var s = Surface{ .pixels = &pixels, .width = 16, .height = 16, .stride = 32, .scale = 2 };
    const full = Rect{ .x = 0, .y = 0, .w = 16, .h = 16 };
    for (0..5) |iteration| {
        for (&pixels, 0..) |*p, i| p.* = @intCast(i * 900 + (if (iteration > 1) @as(usize, 500) else 0));
        const original = pixels;
        if (iteration == 3) s.setClip(.{ .x = 2, .y = 3, .w = 4, .h = 5 }) else s.resetClip();
        s.frost(full, 4, 0xCCDDFF, 170);
        const expected = pixels;
        pixels = original;
        cache.paint(&s, full, 4, 0xCCDDFF, 170);
        try std.testing.expectEqualSlices(u32, &expected, &pixels);
    }
    try std.testing.expectEqual(@as(usize, 2), cache.hits);
    // A resized or differently tinted surface must not reuse the old material.
    s.fill(full, 0x8899AA);
    cache.paint(&s, .{ .x = 1, .y = 1, .w = 12, .h = 12 }, 3, 0xFFFFFF, 100);
    try std.testing.expectEqual(@as(usize, 2), cache.hits);
}

test "incremental frost halo exactly matches full repaint after local mutations" {
    const capacity = 180 * 130 * 4;
    const cache = try std.testing.allocator.create(FrostCache(capacity));
    defer std.testing.allocator.destroy(cache);
    const source = try std.testing.allocator.alloc(u32, capacity);
    defer std.testing.allocator.free(source);
    const pixels = try std.testing.allocator.alloc(u32, capacity);
    defer std.testing.allocator.free(pixels);
    const expected = try std.testing.allocator.alloc(u32, capacity);
    defer std.testing.allocator.free(expected);
    for ([_]i32{ 1, 2 }) |scale| {
        cache.* = .{};
        for (source, 0..) |*p, i| p.* = @intCast((i * 91813) & 0xFFFFFF);
        var s = Surface{ .pixels = pixels.ptr, .width = 180, .height = 130, .stride = 180 * scale, .scale = scale };
        const r = Rect{ .x = 0, .y = 0, .w = 180, .h = 130 };
        for (0..30) |iteration| {
            const pos = (iteration * 3191) % @as(usize, @intCast(180 * 130 * scale * scale));
            source[pos] ^= 0xFFFFFF;
            // Include patches large enough to hit every downsample phase,
            // not only isolated pixels which the four-tap sampler may skip.
            const stride: usize = @intCast(180 * scale);
            const x = (iteration * 13) % (stride - 9);
            const y = (iteration * 7) % (@as(usize, @intCast(130 * scale)) - 7);
            for (0..7) |dy| for (0..9) |dx| {
                source[(y + dy) * stride + x + dx] ^= 0x9F7F3F;
            };
            @memcpy(pixels, source);
            s.frost(r, 18, 0x22243D, 168);
            @memcpy(expected, pixels);
            @memcpy(pixels, source);
            const point = Rect{ .x = @intCast((pos % stride) / @as(usize, @intCast(scale))), .y = @intCast((pos / stride) / @as(usize, @intCast(scale))), .w = 1, .h = 1 };
            const patch = Rect{ .x = @intCast(x / @as(usize, @intCast(scale))), .y = @intCast(y / @as(usize, @intCast(scale))), .w = 10, .h = 8 };
            cache.source_damage = if (iteration % 2 == 0) Rect.unionWith(point, patch) else null;
            cache.paint(&s, r, 18, 0x22243D, 168);
            try std.testing.expectEqualSlices(u32, expected, pixels);
        }
    }
}

test "2x fill and rounded drawing obey logical damage clipping" {
    var pixels = [_]u32{0} ** 256;
    var surface = Surface{ .pixels = &pixels, .width = 8, .height = 8, .stride = 16, .scale = 2 };
    surface.setClip(.{ .x = 2, .y = 2, .w = 3, .h = 3 });
    surface.fill(.{ .x = 0, .y = 0, .w = 8, .h = 8 }, 0xFFFFFF);
    for (0..16) |y| for (0..16) |x| {
        try std.testing.expectEqual(if (x >= 4 and x < 10 and y >= 4 and y < 10) @as(u32, 0xFFFFFF) else 0, pixels[y * 16 + x]);
    };
    surface.rounded(.{ .x = 0, .y = 0, .w = 8, .h = 8 }, 4, 0xFF8800, 255);
    for (0..16) |y| for (0..16) |x| {
        if (x < 4 or x >= 10 or y < 4 or y >= 10) try std.testing.expectEqual(@as(u32, 0), pixels[y * 16 + x]);
    };
}

test "cached dock shadow is identical and partial repaint stays clipped" {
    var cache: FrostCache(4096) = .{};
    var pixels: [4096]u32 = undefined;
    var s = Surface{ .pixels = &pixels, .width = 32, .height = 32, .stride = 64, .scale = 2 };
    const r = Rect{ .x = 10, .y = 2, .w = 12, .h = 12 };
    for (0..4) |iteration| {
        for (&pixels, 0..) |*p, i| p.* = @intCast(i * 700 + (if (iteration > 1) @as(usize, 400) else 0));
        const original = pixels;
        if (iteration == 3) s.setClip(.{ .x = 10, .y = 4, .w = 5, .h = 6 }) else s.resetClip();
        paintShadow(&s, r, SHADOW_PANEL, 4);
        s.frost(r, 4, 0xEAEAFB, 104);
        const expected = pixels;
        pixels = original;
        cache.paintShadowed(&s, r, 4, 0xEAEAFB, 104);
        try std.testing.expectEqualSlices(u32, &expected, &pixels);
    }
    try std.testing.expectEqual(@as(usize, 1), cache.hits);
}

pub fn lerp(a: Color, b: Color, t: u8) Color {
    const ar = (a >> 16) & 0xFF;
    const ag = (a >> 8) & 0xFF;
    const ab = a & 0xFF;
    const br = (b >> 16) & 0xFF;
    const bg = (b >> 8) & 0xFF;
    const bb = b & 0xFF;
    const tt: u32 = t;
    const r = (ar * (255 - tt) + br * tt) / 255;
    const g = (ag * (255 - tt) + bg * tt) / 255;
    const bl = (ab * (255 - tt) + bb * tt) / 255;
    return (r << 16) | (g << 8) | bl;
}

pub fn darken(c: Color, amount: u8) Color {
    const r = ((c >> 16) & 0xFF) * (255 - @as(u32, amount)) / 255;
    const g = ((c >> 8) & 0xFF) * (255 - @as(u32, amount)) / 255;
    const b = (c & 0xFF) * (255 - @as(u32, amount)) / 255;
    return (r << 16) | (g << 8) | b;
}
