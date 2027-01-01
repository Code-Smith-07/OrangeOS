//! Shared SVG-derived desktop artwork. Rendered at native backing scale.
pub const gfx = @import("gfx");
pub const Surface = gfx.Surface;
pub const Rect = gfx.Rect;
const font = @import("typography");
pub const textWidth = font.textWidth;
/// Text styles for `label`: size and weight together (typography.zig).
pub const Text = struct {
    pub const body = font.body;
    pub const strong = font.strong;
    pub const small = font.small;
    pub const section = font.small_strong;
    pub const title = font.title;
    pub const heading = font.heading;
    pub const large = font.large;
    pub const menu = font.menu;
};
/// In the order tools/iconconv/desktop_icons.py bakes them (it checks).
pub const Icon = enum { welcome, terminal, clock, about, windows, appearance, files, browser, editor, viewer, calculator, activity, trash, trash_full, folder, document, image_file, brand, chevron_left, chevron_right, chevron_up, close, minimize, maximize, search, wifi, bluetooth, speaker, sun, battery_charging, battery_plain, controls, sidebar_home, sidebar_apps, sidebar_system, sidebar_trash, sidebar_documents, sym_bell, sym_lock, sym_user, sym_display, sym_keyboard, sym_clock, sym_info, sym_eye, sym_pencil, sym_folder_plus, sym_restore, sym_save, sym_image, sym_disk, sym_reload, sym_plus, sym_minus, pointer, cursor_resize_h, cursor_resize_v, cursor_resize_nwse, cursor_resize_nesw };
pub const Button = struct { id: u32, rect: Rect };

/// The shared toolkit (docs/design/014, M2): one set of measured sizes and
/// one way to draw each control, so every app looks like it belongs to the
/// same system. Sizes are macOS 15's, measured from AppKit.
pub const Metrics = struct {
    /// A toolbar window's top bar, which holds the window buttons.
    pub const toolbar_h: i32 = 52;
    /// Room the window buttons need at the left of a toolbar (19 + 54 + gap).
    pub const buttons_w: i32 = 84;
    /// Toolbar items: 28-point square buttons and 28-point segmented controls.
    pub const toolbar_item: i32 = 28;
    /// Push buttons: regular, small, large.
    pub const push_h: i32 = 32;
    pub const push_small_h: i32 = 27;
    pub const push_large_h: i32 = 40;
    /// Text and search fields.
    pub const field_h: i32 = 21;
    pub const search_h: i32 = 22;
    /// Switch, slider, pop-up button.
    pub const switch_w: i32 = 42;
    pub const switch_h: i32 = 25;
    pub const slider_h: i32 = 28;
    pub const popup_h: i32 = 25;
    /// Table and sidebar rows.
    pub const row_h: i32 = 24;
    /// Corner radii: controls, fields, selection.
    pub const control_radius: i32 = 8;
    pub const field_radius: i32 = 7;
    /// Gaps: between toolbar items, and inside content.
    pub const gap: i32 = 8;
    pub const margin: i32 = 16;
};

/// What a control looks like right now.
pub const ControlState = struct {
    hover: bool = false,
    pressed: bool = false,
    selected: bool = false,
    enabled: bool = true,

    /// From the shared pointer tracker, for the control with this id.
    pub fn of(p: Pointer, id: u32) ControlState {
        return .{ .hover = p.hover == id, .pressed = p.pressed == id and p.hover == id };
    }
};

/// The colours of every app: "Porcelain" (light) and "Graphite" (dark). Two
/// neutral materials and one accent, a deep orange. Text and symbols keep
/// their contrast in both (tested below).
pub const Palette = struct {
    dark: bool,
    /// Behind text and lists; behind cards; a card.
    canvas: u32,
    base: u32,
    card: u32,
    toolbar: u32,
    sidebar: u32,
    hairline: u32,
    hover: u32,
    pressed: u32,
    /// A raised key's face, and a groove something slides in.
    raised: u32,
    well: u32,
    field: u32,
    field_rim: u32,
    placeholder: u32,
    text: u32,
    secondary: u32,
    symbol: u32,
    disabled: u32,
    /// The accent as ink and lines; as a fill under white text; as a tint.
    accent: u32,
    accent_fill: u32,
    accent_soft: u32,
    good: u32,
    bad: u32,
};
pub const PORCELAIN = Palette{
    .dark = false,
    .canvas = 0xFDFDFE,
    .base = 0xF2F2F5,
    .card = 0xFFFFFF,
    .toolbar = 0xFAFAFC,
    .sidebar = 0xF0F0F3,
    .hairline = 0xE3E4E8,
    .hover = 0xE7E8EC,
    .pressed = 0xDBDCE2,
    .raised = 0xFFFFFF,
    .well = 0xE6E7EB,
    .field = 0xFFFFFF,
    .field_rim = 0xCFD1D8,
    .placeholder = 0x767A83,
    .text = 0x17181C,
    .secondary = 0x5A5E67,
    .symbol = 0x3D4047,
    .disabled = 0xB4B7BE,
    .accent = 0xC4460A,
    .accent_fill = 0xC4460A,
    .accent_soft = 0xFBE3D6,
    .good = 0x1F8A4C,
    .bad = 0xB3261E,
};
pub const GRAPHITE = Palette{
    .dark = true,
    .canvas = 0x1C1D20,
    .base = 0x17181B,
    .card = 0x232429,
    .toolbar = 0x202125,
    .sidebar = 0x18191C,
    .hairline = 0x303238,
    .hover = 0x2A2C31,
    .pressed = 0x35373E,
    .raised = 0x34363D,
    .well = 0x121316,
    .field = 0x131417,
    .field_rim = 0x3D4048,
    .placeholder = 0x8B8E97,
    .text = 0xF3F3F5,
    .secondary = 0xA6A9B1,
    .symbol = 0xD2D4D9,
    .disabled = 0x55585F,
    .accent = 0xFF8A45,
    .accent_fill = 0xC4460A,
    .accent_soft = 0x4A2A1A,
    .good = 0x45C47C,
    .bad = 0xFF7B72,
};
/// The palette in use. Peel says which when a window opens and when the
/// theme changes; an app then paints everything again.
pub var Tone: Palette = PORCELAIN;
/// Midnight Aurora is the dark theme.
pub fn setTheme(theme: u32) bool {
    const next = if (theme == 2) &GRAPHITE else &PORCELAIN;
    if (Tone.dark == next.dark) return false;
    Tone = next.*;
    return true;
}

const KEY_SHADOW = gfx.Shadow{ .wide = .{ .blur = 4, .dy = 1, .strength = 34 }, .tight = .{ .blur = 1, .dy = 1, .strength = 26 } };
/// A surface that stands a little out of what it is on: a soft shadow under
/// it and light along its edge, strongest at the top.
pub fn raised(s: *const Surface, r: Rect, radius: i32, fill: u32) void {
    gfx.paintShadow(s, r, KEY_SHADOW, radius);
    s.rounded(r, radius, fill, 255);
    keyEdge(s, r, radius);
}
fn keyEdge(s: *const Surface, r: Rect, radius: i32) void {
    if (Tone.dark) {
        s.edge(r, radius, 0, 1, 0xFFFFFF, 58, 14);
    } else {
        s.edge(r, radius, 0, 1, 0x1A1C24, 30, 62);
    }
}
/// The opposite: a groove or field, shaded under its upper lip.
pub fn sunken(s: *const Surface, r: Rect, radius: i32, fill: u32) void {
    s.rounded(r, radius, fill, 255);
    s.edge(r, radius, 0, 1, 0x000000, if (Tone.dark) 120 else 46, if (Tone.dark) 20 else 12);
}
/// A card on a `base` background.
pub fn cardSurface(s: *const Surface, r: Rect) void {
    raised(s, r, 12, Tone.card);
}
/// The chosen row of a sidebar: a raised key.
pub fn sidebarItem(s: *const Surface, r: Rect, selected: bool, hover: bool, held: bool) void {
    if (selected) raised(s, r, 8, Tone.raised) else if (held) s.rounded(r, 8, Tone.pressed, 255) else if (hover) s.rounded(r, 8, Tone.hover, 255);
}

/// A borderless toolbar button: a symbol on nothing until hovered.
pub fn toolbarButton(s: *const Surface, r: Rect, symbol: Icon, st: ControlState) void {
    if (st.enabled) {
        if (st.pressed) sunken(s, r, Metrics.control_radius, Tone.pressed) else if (st.selected) raised(s, r, Metrics.control_radius, Tone.raised) else if (st.hover) s.rounded(r, Metrics.control_radius, Tone.hover, 255);
    }
    const size: i32 = 18;
    iconTint(s, symbol, r.x + @divTrunc(r.w - size, 2), r.y + @divTrunc(r.h - size, 2), size, if (!st.enabled) Tone.disabled else if (st.selected) Tone.accent else Tone.symbol);
}

/// A push button with a centred label: a raised key, or for the `default`
/// action one in the accent colour.
pub fn pushButton(s: *const Surface, r: Rect, str: []const u8, default: bool, st: ControlState) void {
    const radius = Metrics.control_radius;
    const face = if (!st.enabled) Tone.base else if (default) Tone.accent_fill else Tone.raised;
    if (!st.enabled) {
        s.rounded(r, radius, Tone.hover, 255);
    } else if (st.pressed) {
        sunken(s, r, radius, gfx.lerp(face, 0x000000, if (default) 46 else 20));
    } else {
        gfx.paintShadow(s, r, KEY_SHADOW, radius);
        s.rounded(r, radius, if (st.hover) gfx.lerp(face, if (default or Tone.dark) 0xFFFFFF else 0x000000, if (default) 24 else 10) else face, 255);
        // Coloured keys catch the light on top; plain ones are outlined.
        if (default) {
            s.edge(r, radius, 0, 1, 0x000000, 40, 70);
            s.edge(r, radius, 1, 1, 0xFFFFFF, 92, 0);
        } else keyEdge(s, r, radius);
    }
    const style = if (default) Text.strong else font.menu;
    label(s, str, r.x + @divTrunc(r.w - textWidth(str, style), 2), r.y + @divTrunc(r.h, 2) - 4, style, if (!st.enabled) Tone.disabled else if (default) 0xFFFFFF else Tone.text);
}

/// The frame of a text field: sunken, with an accent ring when focused.
pub fn fieldFrame(s: *const Surface, r: Rect, focused: bool) void {
    const radius = Metrics.field_radius;
    if (focused) s.rounded(.{ .x = r.x - 3, .y = r.y - 3, .w = r.w + 6, .h = r.h + 6 }, radius + 3, Tone.accent, 70);
    s.rounded(r, radius, Tone.field, 255);
    if (focused) s.edge(r, radius, 0, 2, Tone.accent, 255, 255) else {
        s.edge(r, radius, 0, 1, Tone.field_rim, 255, 255);
        s.edge(r, radius, 1, 1, 0x000000, if (Tone.dark) 70 else 16, 0);
    }
}

/// A search field: magnifier, text or placeholder, accent rim when focused.
/// Text that does not fit is cut at the field's edge (never drawn outside).
pub fn searchField(s: *Surface, r: Rect, text: []const u8, placeholder: []const u8, focused: bool) void {
    fieldFrame(s, r, focused);
    iconTint(s, .search, r.x + 6, r.y + @divTrunc(r.h - 14, 2), 14, Tone.secondary);
    const clip = s.clip;
    defer s.setClip(clip);
    s.setClip(Rect.intersect(clip, .{ .x = r.x + 24, .y = r.y, .w = r.w - 30, .h = r.h }));
    const shown = if (text.len > 0) text else placeholder;
    label(s, shown, r.x + 25, r.y + @divTrunc(r.h, 2) - 4, 1, if (text.len > 0) Tone.text else Tone.placeholder);
    if (focused) {
        const caret = r.x + 25 + (if (text.len > 0) textWidth(text, 1) else 0) + 1;
        s.fill(.{ .x = caret, .y = r.y + 4, .w = 1, .h = r.h - 8 }, Tone.accent);
    }
}

/// A segmented control of `count` equal segments: a groove in which one
/// raised key marks the choice.
pub fn segmented(s: *const Surface, r: Rect, count: usize, selected: usize, hover: ?usize) void {
    sunken(s, r, Metrics.control_radius + 1, Tone.well);
    const w = @divTrunc(r.w, @as(i32, @intCast(@max(1, count))));
    for (0..count) |i| {
        const key = Rect{ .x = r.x + @as(i32, @intCast(i)) * w + 2, .y = r.y + 2, .w = w - 4, .h = r.h - 4 };
        if (i == selected) raised(s, key, Metrics.control_radius - 1, Tone.raised) else if (hover == i) s.rounded(key, Metrics.control_radius - 1, Tone.pressed, 255);
    }
}

/// The part of a segmented control a segment covers, for hit testing.
pub fn segment(r: Rect, count: usize, i: usize) Rect {
    const w = @divTrunc(r.w, @as(i32, @intCast(@max(1, count))));
    return .{ .x = r.x + @as(i32, @intCast(i)) * w, .y = r.y, .w = w, .h = r.h };
}

/// One line of editable text: what a rename field, a name sheet or a
/// password field holds. Pure state; `textField` draws it.
pub fn TextInput(comptime capacity: usize) type {
    return struct {
        const Self = @This();
        buf: [capacity]u8 = undefined,
        len: usize = 0,
        caret: usize = 0,

        pub fn text(self: *const Self) []const u8 {
            return self.buf[0..self.len];
        }
        pub fn set(self: *Self, value: []const u8) void {
            self.len = @min(value.len, capacity);
            @memcpy(self.buf[0..self.len], value[0..self.len]);
            self.caret = self.len;
        }
        pub fn clear(self: *Self) void {
            self.len = 0;
            self.caret = 0;
        }
        /// Insert a printable character at the caret; false when full.
        pub fn insert(self: *Self, ch: u8) bool {
            if (ch < 32 or ch > 126 or self.len == capacity) return false;
            var i = self.len;
            while (i > self.caret) : (i -= 1) self.buf[i] = self.buf[i - 1];
            self.buf[self.caret] = ch;
            self.len += 1;
            self.caret += 1;
            return true;
        }
        pub fn backspace(self: *Self) bool {
            if (self.caret == 0) return false;
            self.caret -= 1;
            return self.deleteAtCaret();
        }
        pub fn deleteAtCaret(self: *Self) bool {
            if (self.caret >= self.len) return false;
            var i = self.caret;
            while (i + 1 < self.len) : (i += 1) self.buf[i] = self.buf[i + 1];
            self.len -= 1;
            return true;
        }
        /// Editing keys by set-1 scancode: Backspace, Delete, Left, Right,
        /// Home, End. True when the key was one of them.
        pub fn editKey(self: *Self, code: u8) bool {
            switch (code) {
                0x0E => _ = self.backspace(),
                0x53 => _ = self.deleteAtCaret(),
                0x4B => self.caret -|= 1,
                0x4D => self.caret = @min(self.len, self.caret + 1),
                0x47 => self.caret = 0,
                0x4F => self.caret = self.len,
                else => return false,
            }
            return true;
        }
    };
}

/// A text field around `text`, with the caret after `caret` characters
/// when focused. `secure` shows dots (a password). The text scrolls so the
/// caret stays inside the field and nothing is drawn outside it.
pub fn textField(s: *Surface, r: Rect, text: []const u8, caret: usize, focused: bool, secure: bool, placeholder: []const u8) void {
    fieldFrame(s, r, focused);
    const clip = s.clip;
    defer s.setClip(clip);
    const inner = Rect{ .x = r.x + 7, .y = r.y, .w = r.w - 14, .h = r.h };
    s.setClip(Rect.intersect(clip, inner));
    const base = r.y + @divTrunc(r.h, 2) - 4;
    if (text.len == 0 and !focused) {
        label(s, placeholder, inner.x, base, 1, Tone.placeholder);
        return;
    }
    const dot: i32 = 9;
    const before: i32 = if (secure) @as(i32, @intCast(@min(caret, text.len))) * dot else textWidth(text[0..@min(caret, text.len)], 1);
    const shift = @max(0, before - (inner.w - 2));
    if (secure) {
        for (0..text.len) |i| s.circle(inner.x - shift + @as(i32, @intCast(i)) * dot + 4, r.y + @divTrunc(r.h, 2), 3, Tone.text);
    } else {
        if (text.len == 0) label(s, placeholder, inner.x, base, 1, Tone.placeholder);
        label(s, text, inner.x - shift, base, 1, Tone.text);
    }
    if (focused) s.fill(.{ .x = inner.x - shift + before, .y = r.y + 4, .w = 1, .h = r.h - 8 }, Tone.accent);
}

/// A switch (42 x 25): a groove that fills with the accent, and a knob.
pub fn switchControl(s: *const Surface, r: Rect, on: bool) void {
    const radius = @divTrunc(r.h + 1, 2);
    sunken(s, r, radius, if (on) Tone.accent_fill else if (Tone.dark) 0x3A3D44 else 0xD2D4DA);
    knob(s, if (on) r.right() - @divTrunc(r.h, 2) - 1 else r.x + @divTrunc(r.h, 2), r.y + @divTrunc(r.h, 2), @divTrunc(r.h - 4, 2), true);
}

/// A round knob centred on a point: white, lit from above.
pub fn knob(s: *const Surface, x: i32, y: i32, radius: i32, enabled: bool) void {
    const r = Rect{ .x = x - radius, .y = y - radius, .w = radius * 2 + 1, .h = radius * 2 + 1 };
    gfx.paintShadow(s, r, .{ .wide = .{ .blur = 5, .dy = 2, .strength = 62 }, .tight = .{ .blur = 1, .dy = 1, .strength = 40 } }, radius);
    s.rounded(r, radius + 1, if (enabled) 0xFFFFFF else Tone.disabled, 255);
    s.edge(r, radius + 1, 0, 1, 0x000000, 22, 60);
}

/// A slider's or meter's bar, filled to `level` percent.
pub fn track(s: *const Surface, r: Rect, level: i32, fill: u32) void {
    sunken(s, r, @divTrunc(r.h + 1, 2), if (Tone.dark) 0x3A3D44 else 0xDADCE1);
    const w = @divTrunc(r.w * @max(0, @min(100, level)), 100);
    if (w > 0) s.rounded(.{ .x = r.x, .y = r.y, .w = @max(w, r.h), .h = r.h }, @divTrunc(r.h + 1, 2), fill, 255);
}

/// A sheet, as on the Mac: the window dims and a panel asks one question
/// with up to three buttons, the last one the default (accent) action.
pub const Sheet = struct {
    panel: Rect,
    buttons: [3]Rect = undefined,
    count: usize,
    /// Where an optional text field goes (under the message).
    field: Rect,

    pub fn layout(window_w: i32, window_h: i32, button_count: usize, with_field: bool) Sheet {
        const w: i32 = @min(@as(i32, 380), window_w - 32);
        const h: i32 = if (with_field) 176 else 142;
        const panel = Rect{ .x = @divTrunc(window_w - w, 2), .y = @max(8, @divTrunc(window_h - h, 3)), .w = w, .h = h };
        var sheet = Sheet{ .panel = panel, .count = @min(button_count, 3), .field = .{ .x = panel.x + 20, .y = panel.y + 84, .w = w - 40, .h = 24 } };
        const bw: i32 = @min(@as(i32, 104), @divTrunc(w - 40 - 16, 3));
        var x = panel.right() - 20;
        var i = sheet.count;
        while (i > 0) {
            i -= 1;
            x -= bw;
            sheet.buttons[i] = .{ .x = x, .y = panel.bottom() - 20 - Metrics.push_small_h, .w = bw, .h = Metrics.push_small_h };
            x -= 8;
        }
        return sheet;
    }

    pub fn paint(self: Sheet, s: *Surface, window_w: i32, window_h: i32, title: []const u8, message: []const u8, labels: []const []const u8, pointer: Pointer, first_id: u32) void {
        s.rounded(.{ .x = 0, .y = 0, .w = window_w, .h = window_h }, 0, 0x000000, if (Tone.dark) 110 else 54);
        const p = self.panel;
        gfx.paintShadow(s, p, gfx.SHADOW_PANEL, 16);
        s.rounded(p, 16, if (Tone.dark) 0x292B30 else 0xFFFFFF, 255);
        s.edge(p, 16, 0, 1, if (Tone.dark) 0xFFFFFF else 0x000000, if (Tone.dark) 60 else 24, if (Tone.dark) 16 else 50);
        label(s, fitting(title, p.w - 40), p.x + 20, p.y + 22, Text.title, Tone.text);
        label(s, fitting(message, p.w - 40), p.x + 20, p.y + 56, 1, Tone.secondary);
        for (0..self.count) |i| {
            pushButton(s, self.buttons[i], labels[i], i + 1 == self.count, ControlState.of(pointer, first_id + @as(u32, @intCast(i))));
        }
    }
};

/// `text` when it fits in `width`; otherwise as much of it as fits followed
/// by "...", written into `buf`. For names that can be any length (a file,
/// a folder, a document): a cut name must say that it was cut.
pub fn elide(buf: []u8, text: []const u8, width: i32) []const u8 {
    if (textWidth(text, 1) <= width) return text;
    const dots = "...";
    const room = width - textWidth(dots, 1);
    if (room <= 0) return "";
    var n = @min(text.len, buf.len - dots.len);
    while (n > 0 and textWidth(text[0..n], 1) > room) n -= 1;
    // No space before the dots.
    while (n > 0 and text[n - 1] == ' ') n -= 1;
    if (n == 0) return "";
    @memcpy(buf[0..n], text[0..n]);
    @memcpy(buf[n..][0..dots.len], dots);
    return buf[0 .. n + dots.len];
}

/// The longest prefix of `text` that fits in `width` at text scale 1.
pub fn fitting(text: []const u8, width: i32) []const u8 {
    var n = text.len;
    while (n > 0 and textWidth(text[0..n], 1) > width) n -= 1;
    return text[0..n];
}
/// Capture starts on press; moving onto a button while held cannot activate it.
pub const Pointer = struct {
    hover: u32 = 0,
    pressed: u32 = 0,
    down: bool = false,
    pub fn visualChanged(self: Pointer, old: Pointer) bool {
        return self.hover != old.hover or self.pressed != old.pressed;
    }
    pub fn update(self: *Pointer, x: i32, y: i32, buttons: u8, targets: []const Button) u32 {
        var hit: u32 = 0;
        for (targets) |t| if (t.rect.contains(x, y)) {
            hit = t.id;
            break;
        };
        const down = buttons & 1 != 0;
        self.hover = hit;
        if (down and !self.down) self.pressed = hit;
        const action = if (!down and self.down and self.pressed == hit) hit else 0;
        if (!down) self.pressed = 0;
        self.down = down;
        return action;
    }
};

pub fn surface(win: anytype) Surface {
    return .{ .pixels = win.pixels, .width = win.width, .height = win.height, .stride = win.stride, .scale = win.scale };
}

/// Publish only a completed rectangle from a private frame. This avoids
/// exposing multi-pass construction and reduces compositor work; the row copy
/// is still not the future atomic buffer-ownership protocol.
pub fn publishRegion(win: anytype, pixels: []const u32, rect: Rect) void {
    const r = Rect.intersect(rect, .{ .x = 0, .y = 0, .w = win.width, .h = win.height });
    if (r.isEmpty()) return;
    var y = r.y * win.scale;
    while (y < r.bottom() * win.scale) : (y += 1) {
        const start: usize = @intCast(y * win.stride + r.x * win.scale);
        const n: usize = @intCast(r.w * win.scale);
        @memcpy(win.pixels[start..][0..n], pixels[start..][0..n]);
    }
    win.commit(r.x, r.y, r.w, r.h);
}

pub fn gradient(s: *Surface, r: Rect, radius: i32, top: u32, bottom: u32) void {
    const clip = s.clip;
    defer s.setClip(clip);
    var y = @max(r.y, clip.y);
    while (y < @min(r.bottom(), clip.bottom())) : (y += 1) {
        s.setClip(Rect.intersect(clip, .{ .x = r.x, .y = y, .w = r.w, .h = 1 }));
        s.rounded(r, radius, gfx.lerp(top, bottom, @intCast(@divTrunc((y - r.y) * 255, @max(1, r.h - 1)))), 255);
    }
}

const atlas = @embedFile("icons.bin");
const SLOTS = 6;
const HEADER = 4 + SLOTS * 8;
fn u16at(at: usize) usize {
    return @as(usize, atlas[at]) | (@as(usize, atlas[at + 1]) << 8);
}
fn u32at(at: usize) usize {
    return u16at(at) | (u16at(at + 2) << 16);
}

/// One size an icon is stored at.
const Level = struct {
    width: usize,
    height: usize,
    offset: usize,
    /// A symbol's own colour (its pixels are alpha only), or null: artwork.
    ink: ?u32,

    fn pixel(self: Level, x: usize, y: usize) u32 {
        if (self.ink) |ink| {
            const a: u32 = atlas[self.offset + y * self.width + x];
            return (a << 24) | (((ink >> 16) & 255) * a / 255) << 16 | (((ink >> 8) & 255) * a / 255) << 8 | (ink & 255) * a / 255;
        }
        const p = self.offset + (y * self.width + x) * 4;
        return (@as(u32, atlas[p + 3]) << 24) | (@as(u32, atlas[p]) << 16) | (@as(u32, atlas[p + 1]) << 8) | atlas[p + 2];
    }
};

/// The stored size to draw `physical` pixels from: the smallest that is at
/// least as large, so nothing is enlarged while a larger one exists.
fn levelFor(kind: Icon, physical: usize) Level {
    const h = @as(usize, @intFromEnum(kind)) * HEADER;
    const color: u32 = @intCast(u32at(h));
    var best: usize = 0;
    for (0..SLOTS) |i| {
        const width = u16at(h + 4 + i * 8);
        if (width == 0 or width < physical) break;
        best = i;
    }
    const at = h + 4 + best * 8;
    return .{ .width = u16at(at), .height = u16at(at + 2), .offset = u32at(at + 4), .ink = if (color == 0) null else color & 0xFFFFFF };
}

fn mix(a: u32, b: u32, t: u8) u32 {
    const alpha = ((a >> 24) * (255 - @as(u32, t)) + (b >> 24) * t) / 255;
    return (alpha << 24) | gfx.lerp(a, b, t);
}
/// An icon in its own colours. Premultiplied alpha throughout, so soft edges
/// have no dark halo.
pub fn icon(s: *const Surface, kind: Icon, x: i32, y: i32, size: i32) void {
    drawIcon(s, kind, x, y, size, null);
}
/// A symbol's shape in any colour.
pub fn iconTint(s: *const Surface, kind: Icon, x: i32, y: i32, size: i32, color: u32) void {
    drawIcon(s, kind, x, y, size, color);
}
fn drawIcon(s: *const Surface, kind: Icon, x: i32, y: i32, size: i32, tint: ?u32) void {
    if (size <= 0) return;
    const r = Rect.intersect(Rect.intersect(.{ .x = x, .y = y, .w = size, .h = size }, s.clip), .{ .x = 0, .y = 0, .w = s.width, .h = s.height });
    const physical = size * s.scale;
    const level = levelFor(kind, @intCast(physical));
    const exact = level.width == physical and level.height == physical;
    var yy = r.y * s.scale;
    while (yy < r.bottom() * s.scale) : (yy += 1) {
        const sy: usize = @intCast(@max(0, @divTrunc((2 * (yy - y * s.scale) + 1) * @as(i32, @intCast(level.height)) * 128, physical) - 128));
        const y0 = @min(level.height - 1, sy >> 8);
        const y1 = @min(level.height - 1, y0 + 1);
        var xx = r.x * s.scale;
        while (xx < r.right() * s.scale) : (xx += 1) {
            const p = if (exact) level.pixel(@intCast(xx - x * s.scale), @intCast(yy - y * s.scale)) else between: {
                const sx: usize = @intCast(@max(0, @divTrunc((2 * (xx - x * s.scale) + 1) * @as(i32, @intCast(level.width)) * 128, physical) - 128));
                const x0 = @min(level.width - 1, sx >> 8);
                const x1 = @min(level.width - 1, x0 + 1);
                const top = mix(level.pixel(x0, y0), level.pixel(x1, y0), @truncate(sx));
                const bottom = mix(level.pixel(x0, y1), level.pixel(x1, y1), @truncate(sx));
                break :between mix(top, bottom, @truncate(sy));
            };
            const alpha = p >> 24;
            if (alpha == 0) continue;
            const bg = s.getPhysical(xx, yy);
            if (tint) |color| {
                s.putPhysical(xx, yy, gfx.lerp(bg, color, @intCast(alpha)));
                continue;
            }
            const red: u32 = @min(255, ((p >> 16) & 255) + ((bg >> 16) & 255) * (255 - alpha) / 255);
            const green: u32 = @min(255, ((p >> 8) & 255) + ((bg >> 8) & 255) * (255 - alpha) / 255);
            const blue: u32 = @min(255, (p & 255) + (bg & 255) * (255 - alpha) / 255);
            s.putPhysical(xx, yy, (red << 16) | (green << 8) | blue);
        }
    }
}

/// A battery with its charge drawn inside; with a bolt instead while the
/// computer is on power. `percent` null (not known) leaves it empty.
pub fn battery(s: *const Surface, x: i32, y: i32, size: i32, percent: ?u8, on_power: bool, color: u32) void {
    iconTint(s, if (on_power) .battery_charging else .battery_plain, x, y, size, color);
    const charge = percent orelse return;
    if (on_power or charge == 0) return;
    // The inside of symbols/battery.svg, in its units (the drawing is shown
    // from unit 1 to 23): 5 to 16 across, 9 to 15 down.
    const physical = size * s.scale;
    const left = x * s.scale + @divTrunc(4 * physical + 11, 22);
    const right = x * s.scale + @divTrunc(15 * physical + 11, 22);
    const top = y * s.scale + @divTrunc(8 * physical + 11, 22);
    const bottom = y * s.scale + @divTrunc(14 * physical + 11, 22);
    const end = left + @max(1, @divTrunc((right - left) * @min(charge, 100) + 50, 100));
    const ink: u32 = if (charge <= 20) 0xE0342B else color;
    var yy = top;
    while (yy < bottom) : (yy += 1) {
        var xx = left;
        while (xx < end) : (xx += 1) {
            const px = @divFloor(xx, s.scale);
            const py = @divFloor(yy, s.scale);
            if (s.clip.contains(px, py) and px >= 0 and py >= 0 and px < s.width and py < s.height) s.putPhysical(xx, yy, ink);
        }
    }
}

pub fn label(s: *const Surface, str: []const u8, x: i32, y: i32, scale: i32, color: u32) void {
    font.drawText(s, str, x, y, scale, color);
}

/// Eight-logical-pixel cells, matching Squeeze's bundled monospace atlas.
pub fn monoLabel(s: *const Surface, str: []const u8, x: i32, y: i32, color: u32) void {
    for (str, 0..) |ch, i| font.drawMono(s, ch, x + @as(i32, @intCast(i)) * 8, y, color);
}

test "every icon is stored at the sizes it is shown at" {
    const std = @import("std");
    // The dock at 2x, Spotlight, and small symbols are drawn pixel for pixel.
    for ([_]Icon{ .welcome, .terminal, .clock, .about, .windows, .appearance, .files, .browser, .editor, .viewer, .calculator, .activity, .trash, .trash_full }) |kind| {
        try std.testing.expectEqual(@as(usize, 88), levelFor(kind, 88).width);
        try std.testing.expectEqual(@as(usize, 60), levelFor(kind, 60).width);
    }
    for ([_]Icon{ .wifi, .search, .controls, .sym_bell, .battery_plain }) |kind| try std.testing.expectEqual(@as(usize, 40), levelFor(kind, 40).width);
    inline for (std.meta.tags(Icon)) |kind| {
        // Larger than any stored size uses the largest; levels never grow.
        const largest = levelFor(kind, 4000).width;
        try std.testing.expectEqual(largest, levelFor(kind, largest).width);
        try std.testing.expect(levelFor(kind, 1).width <= largest);
    }
}

test "a battery shows its charge inside its outline" {
    const std = @import("std");
    var pixels: [48 * 48]u32 = undefined;
    var counts: [3]usize = undefined;
    for ([_]?u8{ null, 50, 100 }, 0..) |charge, i| {
        @memset(&pixels, 0xFFFFFF);
        var s = Surface{ .pixels = &pixels, .width = 24, .height = 24, .stride = 48, .scale = 2 };
        s.setClip(.{ .x = 0, .y = 0, .w = 24, .h = 24 });
        battery(&s, 0, 0, 24, charge, false, 0x000000);
        counts[i] = 0;
        for (pixels) |p| counts[i] += @intFromBool(p == 0);
    }
    try std.testing.expect(counts[0] < counts[1] and counts[1] < counts[2]);
}

test "monochrome SVG symbols preserve alpha and theme contrast" {
    const std = @import("std");
    var pixels: [128 * 128]u32 = undefined;
    for ([_]i32{ 1, 2 }) |scale| {
        var s = Surface{ .pixels = &pixels, .width = 64, .height = 64, .stride = 64 * scale, .scale = scale };
        for ([_]u32{ 0x17334D, 0xF4F7FF }) |color| {
            @memset(&pixels, 0);
            s.setClip(.{ .x = 10, .y = 10, .w = 20, .h = 20 });
            iconTint(&s, .wifi, 0, 0, 40, color);
            var changed: usize = 0;
            for (0..@intCast(64 * scale)) |y| for (0..@intCast(64 * scale)) |x| {
                const p = pixels[y * @as(usize, @intCast(s.stride)) + x];
                if (!s.clip.contains(@divTrunc(@as(i32, @intCast(x)), scale), @divTrunc(@as(i32, @intCast(y)), scale))) {
                    try std.testing.expectEqual(@as(u32, 0), p);
                } else if (p != 0) {
                    changed += 1;
                    inline for (.{ 0, 8, 16 }) |shift| try std.testing.expect(((p >> shift) & 255) <= ((color >> shift) & 255));
                }
            };
            try std.testing.expect(changed > 0);
        }
    }
}

test "every SVG sprite renders at 1x and 2x with clipped alpha edges" {
    const std = @import("std");
    var pixels: [128 * 128]u32 = undefined;
    for ([_]i32{ 1, 2 }) |scale| {
        var s = Surface{ .pixels = &pixels, .width = 64, .height = 64, .stride = 64 * scale, .scale = scale };
        inline for (std.meta.tags(Icon)) |kind| {
            @memset(&pixels, 0xCACACA);
            s.setClip(.{ .x = 8, .y = 8, .w = 42, .h = 42 });
            icon(&s, kind, 2, 2, 52);
            var changed: usize = 0;
            for (0..@intCast(64 * scale)) |y| for (0..@intCast(64 * scale)) |x| {
                const pixel = pixels[y * @as(usize, @intCast(s.stride)) + x];
                if (!s.clip.contains(@divTrunc(@as(i32, @intCast(x)), scale), @divTrunc(@as(i32, @intCast(y)), scale))) {
                    try std.testing.expectEqual(@as(u32, 0xCACACA), pixel);
                } else if (pixel != 0xCACACA) changed += 1;
            };
            try std.testing.expect(changed > 0);
        }
    }
}

test "toolkit controls stay inside their rectangles" {
    const std = @import("std");
    var pixels: [120 * 60 * 4]u32 = undefined;
    for ([_]i32{ 1, 2 }) |scale| {
        @memset(&pixels, 0x123456);
        var s = Surface{ .pixels = &pixels, .width = 120, .height = 60, .stride = 120 * scale, .scale = scale };
        const r = Rect{ .x = 10, .y = 10, .w = 90, .h = Metrics.search_h };
        // A long query is cut at the field's edge, never drawn past it.
        searchField(&s, r, "a very long search that will not fit here", "Search", false);
        pushButton(&s, .{ .x = 10, .y = 34, .w = 60, .h = Metrics.push_small_h - 2 }, "OK", true, .{});
        for (0..@intCast(60 * scale)) |y| for (0..@intCast(120 * scale)) |x| {
            const lx = @divTrunc(@as(i32, @intCast(x)), scale);
            const ly = @divTrunc(@as(i32, @intCast(y)), scale);
            const inside = (lx >= 10 and lx < 100 and ly >= 10 and ly < 10 + Metrics.search_h) or
                // The button stands out of the page: its shadow reaches a little further.
                KEY_SHADOW.extent(.{ .x = 10, .y = 34, .w = 60, .h = Metrics.push_small_h - 2 }).contains(lx, ly);
            if (!inside) try std.testing.expectEqual(@as(u32, 0x123456), pixels[y * @as(usize, @intCast(s.stride)) + x]);
        };
    }
    try std.testing.expectEqualStrings("Doc", fitting("Documents", textWidth("Doc", 1)));
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("Documents", elide(&buf, "Documents", 500));
    const cut = elide(&buf, "A very long folder name indeed", 90);
    try std.testing.expect(std.mem.endsWith(u8, cut, "...") and textWidth(cut, 1) <= 90 and cut.len > 3);
    try std.testing.expectEqualStrings("", elide(&buf, "Documents", 4));
    try std.testing.expectEqual(@as(usize, 0), fitting("Documents", 0).len);
}

test "text input edits at the caret and never overflows" {
    const std = @import("std");
    var t: TextInput(6) = .{};
    for ("abc") |c| try std.testing.expect(t.insert(c));
    try std.testing.expect(t.editKey(0x4B)); // left
    try std.testing.expect(t.insert('X'));
    try std.testing.expectEqualStrings("abXc", t.text());
    try std.testing.expect(t.editKey(0x0E)); // backspace removes X
    try std.testing.expectEqualStrings("abc", t.text());
    try std.testing.expect(t.editKey(0x47) and t.editKey(0x53)); // home, delete
    try std.testing.expectEqualStrings("bc", t.text());
    try std.testing.expect(!t.insert(7)); // not printable
    t.set("123456789");
    try std.testing.expectEqualStrings("123456", t.text());
    try std.testing.expect(!t.insert('x')); // full
    try std.testing.expect(!t.editKey(0x1C));
}

test "sheets keep their buttons inside the panel at any window size" {
    const std = @import("std");
    for ([_]i32{ 200, 320, 560, 1262 }) |w| for ([_]usize{ 1, 2, 3 }) |n| {
        const sheet = Sheet.layout(w, 300, n, true);
        try std.testing.expect(sheet.panel.x >= 0 and sheet.panel.right() <= w);
        var last: i32 = sheet.panel.x;
        for (sheet.buttons[0..n]) |b| {
            try std.testing.expect(b.x >= last and b.right() <= sheet.panel.right() - 20 and b.w > 20);
            last = b.right();
        }
        try std.testing.expect(sheet.field.bottom() < sheet.buttons[0].y);
    };
}

test "pointer only activates the originally pressed target" {
    const std = @import("std");
    const buttons = [_]Button{ .{ .id = 1, .rect = .{ .x = 10, .y = 10, .w = 20, .h = 20 } }, .{ .id = 2, .rect = .{ .x = 40, .y = 10, .w = 20, .h = 20 } } };
    var p: Pointer = .{};
    const idle = p;
    try std.testing.expectEqual(@as(u32, 0), p.update(0, 0, 1, &buttons));
    try std.testing.expect(!p.visualChanged(idle));
    try std.testing.expectEqual(@as(u32, 0), p.update(15, 15, 0, &buttons));
    _ = p.update(15, 15, 1, &buttons);
    try std.testing.expectEqual(@as(u32, 0), p.update(45, 15, 0, &buttons));
    _ = p.update(15, 15, 1, &buttons);
    try std.testing.expectEqual(@as(u32, 1), p.update(15, 15, 0, &buttons));
    _ = p.update(15, 15, 1, &buttons);
    try std.testing.expectEqual(@as(u32, 0), p.update(-100, -100, 0, &buttons));
}

test "private publication clips rows at 1x and 2x and skips empty damage" {
    const std = @import("std");
    const Window = struct {
        width: i32 = 8,
        height: i32 = 6,
        stride: i32,
        scale: i32,
        pixels: [*]u32,
        commits: usize = 0,
        damage: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
        pub fn commit(self: *@This(), x: i32, y: i32, w: i32, h: i32) void {
            self.commits += 1;
            self.damage = .{ .x = x, .y = y, .w = w, .h = h };
        }
    };
    var pixels: [8 * 6 * 4]u32 = undefined;
    const source = [_]u32{0xABCDEF} ** pixels.len;
    for ([_]i32{ 1, 2 }) |scale| {
        @memset(&pixels, 0x123456);
        var win = Window{ .stride = 8 * scale, .scale = scale, .pixels = &pixels };
        publishRegion(&win, &source, .{ .x = -2, .y = 2, .w = 5, .h = 8 });
        try std.testing.expectEqual(@as(usize, 1), win.commits);
        try std.testing.expectEqualDeep(Rect{ .x = 0, .y = 2, .w = 3, .h = 4 }, win.damage);
        for (0..@intCast(6 * scale)) |y| for (0..@intCast(8 * scale)) |x| {
            try std.testing.expectEqual(if (y >= 2 * scale and x < 3 * scale) @as(u32, 0xABCDEF) else @as(u32, 0x123456), pixels[y * @as(usize, @intCast(win.stride)) + x]);
        };
        publishRegion(&win, &source, .{ .x = 8, .y = 0, .w = 2, .h = 2 });
        try std.testing.expectEqual(@as(usize, 1), win.commits);
    }
}

test "text and symbols keep their contrast in both palettes" {
    const std = @import("std");
    const Lum = struct {
        fn of(c: u32) f64 {
            var out: f64 = 0;
            for ([_]u5{ 16, 8, 0 }, [_]f64{ 0.2126, 0.7152, 0.0722 }) |shift, weight| {
                const v = @as(f64, @floatFromInt((c >> shift) & 255)) / 255.0;
                out += weight * (if (v <= 0.04045) v / 12.92 else std.math.pow(f64, (v + 0.055) / 1.055, 2.4));
            }
            return out;
        }
        fn ratio(a: u32, b: u32) f64 {
            const x = of(a);
            const y = of(b);
            return (@max(x, y) + 0.05) / (@min(x, y) + 0.05);
        }
    };
    for ([_]Palette{ PORCELAIN, GRAPHITE }) |p| {
        for ([_]u32{ p.canvas, p.base, p.card, p.toolbar, p.sidebar, p.raised }) |ground| {
            try std.testing.expect(Lum.ratio(p.text, ground) >= 7);
            try std.testing.expect(Lum.ratio(p.secondary, ground) >= 4.5);
            try std.testing.expect(Lum.ratio(p.bad, ground) >= 4.5);
            try std.testing.expect(Lum.ratio(p.accent, ground) >= 4.3);
            try std.testing.expect(Lum.ratio(p.good, ground) >= 3);
        }
        try std.testing.expect(Lum.ratio(p.placeholder, p.field) >= 4);
        try std.testing.expect(Lum.ratio(0xFFFFFF, p.accent_fill) >= 4.5);
    }
}
