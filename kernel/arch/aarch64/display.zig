//! The screen on Arm machines: a picture in ordinary memory, shown by the
//! virtual GPU (virtio_gpu.zig). 2560x1600 as the PC desktop's
//! (boot/limine.conf), or the size the launcher says the computer's own
//! screen shows pixel for pixel (bootinfo.screen). Peel draws at 2x on all.
//!
//! The kernel draws the boot picture here; then Peel takes the memory over
//! (fb_acquire, fb_map) exactly as it takes over the PC's framebuffer. One
//! difference: a virtual GPU only shows what it is told changed, so after
//! drawing, Peel calls fb_flush with the rectangle (FbInfo says so).

const font = @import("../../drivers/video/font.zig");
const framebuffer = @import("../../drivers/video/framebuffer.zig");
const pmm = @import("../../mm/pmm.zig");
const gpu = @import("virtio_gpu.zig");

const bootinfo = @import("bootinfo.zig");

pub var WIDTH: u32 = 2560;
pub var HEIGHT: u32 = 1600;
/// The boot picture is laid out in 2x2-pixel points, centred.
const S = 2;
const CANVAS: u32 = 0x14161C;

/// One pixel is 0x00RRGGBB.
var pixels: [*]u32 = undefined;
var ready = false;

/// True when a virtual GPU was found and now shows the picture.
pub fn init(transport_physical: u64) bool {
    if (bootinfo.screen) |size| {
        WIDTH = size[0];
        HEIGHT = size[1];
    }
    const bytes: usize = @as(usize, WIDTH) * HEIGHT * 4;
    const order = pmm.orderFor((bytes + 4095) / 4096);
    const phys = pmm.allocOrderZeroed(order) catch return false;
    pixels = @ptrFromInt(pmm.physToVirt(phys));
    if (!gpu.init(transport_physical, @intFromPtr(pixels), WIDTH, HEIGHT)) return false;
    framebuffer.adopt(.{
        .base = @ptrCast(pixels),
        .width = WIDTH,
        .height = HEIGHT,
        .pitch = WIDTH * 4,
        .bpp = 32,
        .red_shift = 16,
        .green_shift = 8,
        .blue_shift = 0,
    });
    ready = true;
    return true;
}

pub fn present() bool {
    return gpu.flush(0, 0, WIDTH, HEIGHT);
}

/// Does a program drawing on the screen need to call fb_flush? Yes here.
pub fn needsFlush() bool {
    return ready;
}

/// Show what changed in a rectangle of screen pixels.
pub fn flushRect(x: u32, y: u32, w: u32, h: u32) bool {
    if (!ready or x >= WIDTH or y >= HEIGHT or w == 0 or h == 0) return false;
    return gpu.flush(x, y, @min(w, WIDTH - x), @min(h, HEIGHT - y));
}

/// Fill a rectangle given in points (two pixels each).
fn fill(x: usize, y: usize, w: usize, h: usize, color: u32) void {
    var yy = y * S;
    while (yy < @min((y + h) * S, HEIGHT)) : (yy += 1) {
        const from = @min(x * S, WIDTH);
        @memset(pixels[yy * WIDTH + from ..][0 .. @min((x + w) * S, WIDTH) - from], color);
    }
}

fn text(str: []const u8, x: usize, y: usize, scale: usize, color: u32) void {
    for (str, 0..) |c, i| {
        const g = font.glyph(c);
        for (0..8) |row| for (0..8) |col| {
            if (g[row] & (@as(u8, 0x80) >> @intCast(col)) != 0) fill(x + (i * 8 + col) * scale, y + row * scale, scale, scale, color);
        };
    }
}

fn centred(str: []const u8, y: usize, scale: usize, color: u32) void {
    text(str, (WIDTH / S - str.len * 8 * scale) / 2, y, scale, color);
}

/// The boot picture: a solid dark canvas, one orange with a highlight where
/// the light falls on it (top left), a leaf, the name and one status line.
pub fn splash(status: []const u8) void {
    const orange: u32 = 0xFF8A1F;
    const shade: u32 = 0xE06A00;
    const shine: u32 = 0xFFC078;
    const leaf: u32 = 0x3DA55C;
    fill(0, 0, WIDTH / S, HEIGHT / S, CANVAS);

    // Drawn at full resolution, so the edge is smooth at 2x.
    const cx: i32 = @intCast(WIDTH / 2);
    const cy: i32 = @intCast((HEIGHT / S / 2 - 70) * S);
    const r: i32 = 80 * S;
    var y: i32 = -r - 10 * S;
    while (y <= r) : (y += 1) {
        var x: i32 = -r - 10 * S;
        while (x <= r + 10 * S) : (x += 1) {
            const px: usize = @intCast(cx + x);
            const py: usize = @intCast(cy + y);
            if (x * x + y * y < r * r) {
                // Same hue throughout: lit towards the top left, deeper
                // towards the bottom right, a small bright reflection.
                const lx = x + 30 * S;
                const ly = y + 34 * S;
                var c = orange;
                if ((x + 16 * S) * (x + 16 * S) + (y + 18 * S) * (y + 18 * S) > 74 * 74 * S * S) c = shade;
                if (lx * lx + ly * ly < 15 * 15 * S * S) c = shine;
                pixels[py * WIDTH + px] = c;
            }
            const leaf_x = x - 26 * S;
            const leaf_y = y + 84 * S;
            if (leaf_x * leaf_x + leaf_y * leaf_y * 4 < 24 * 24 * S * S) pixels[py * WIDTH + px] = leaf;
        }
    }
    centred("Orange OS", HEIGHT / S / 2 + 50, 4, 0xF4F4F6);
    centred("Arm64 native", HEIGHT / S / 2 + 100, 2, orange);
    centred(status, HEIGHT / S / 2 + 140, 1, 0x9A9CA6);
}
