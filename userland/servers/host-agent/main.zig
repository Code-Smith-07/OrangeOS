//! Authenticated readback; only non-identifying hardware state is published.
const pulp = @import("pulp");
const std = @import("std");
const wire = @import("host_protocol");
fn io(op: u64, bytes: []u8) i64 {
    return pulp.syscall3(110, op, @intFromPtr(bytes.ptr), bytes.len);
}
fn send(method: u16, id: u32, payload: []const u8) bool {
    var packet: [80]u8 = undefined;
    wire.header(packet[0..16], 0, method, id, payload.len) catch return false;
    @memcpy(packet[16..][0..payload.len], payload);
    return io(1, packet[0 .. 16 + payload.len]) == 16 + payload.len;
}

// ── Clipboard (docs/design/014, M10) ────────────────────────────────────────
// Kept in step with the Mac's through methods 10 (read) and 11 (write), in
// pieces of 4000 bytes. The companion answers only while the person allows
// it. Text is never logged, only its length.
const PIECE = 4000;
var clip_text: [pulp.CLIPBOARD_MAX]u8 = undefined;
var clip_packet: [16 + 8 + PIECE]u8 = undefined;
/// The Mac's change last looked at, and how much of its text has arrived.
var mac_change: u32 = 0;
var mac_received: usize = 0;
/// The guest clipboard's change last exchanged; one being sent has a length.
var guest_change: u32 = 0;
var sending_change: u32 = 0;
var sending_len: usize = 0;
var sent_len: usize = 0;
/// After a refusal, when to ask again.
var clip_retry: u64 = 0;

fn clipForget() void {
    mac_change = 0;
    mac_received = 0;
    sent_len = 0;
    sending_len = 0;
    clip_retry = 0;
}

/// Send a packet larger than one transport call takes.
fn sendLong(method: u16, id: u32, payload_len: usize) bool {
    wire.header(clip_packet[0..16], 0, method, id, payload_len) catch return false;
    var done: usize = 0;
    var tries: usize = 0;
    while (done < 16 + payload_len) {
        const n = @min(512, 16 + payload_len - done);
        if (io(1, clip_packet[done..][0..n]) == n) {
            done += n;
            continue;
        }
        // Every buffer is on its way; the host empties them quickly.
        tries += 1;
        if (tries > 200) return false;
        pulp.sleepMs(2);
    }
    return true;
}

fn sendClipboard(method: u16, id: u32) bool {
    const words = clip_packet[16..24];
    if (method == 10) {
        std.mem.writeInt(u32, words[0..4], mac_change, .little);
        std.mem.writeInt(u32, words[4..8], @intCast(mac_received), .little);
        return sendLong(10, id, 8);
    }
    const n = @min(PIECE, sending_len - sent_len);
    std.mem.writeInt(u32, words[0..4], @intCast(sending_len), .little);
    std.mem.writeInt(u32, words[4..8], @intCast(sent_len), .little);
    @memcpy(clip_packet[24..][0..n], clip_text[sent_len..][0..n]);
    return sendLong(11, id, 8 + n);
}

/// The Mac's answer to 10. True when another piece is to be fetched now.
fn clipReceived(payload: []const u8) bool {
    if (payload.len < 8) return false;
    const change = std.mem.readInt(u32, payload[0..4], .little);
    const total = std.mem.readInt(u32, payload[4..8], .little);
    const text = payload[8..];
    if (total == 0 or total > clip_text.len or mac_received + text.len > total) {
        mac_change = change;
        mac_received = 0;
        return false;
    }
    @memcpy(clip_text[mac_received..][0..text.len], text);
    mac_received += text.len;
    if (mac_received < total) {
        if (text.len > 0) return true;
        mac_received = 0;
        return false;
    }
    mac_change = change;
    mac_received = 0;
    // Something copied here meanwhile is newer than the Mac's: keep it.
    if (guest_change != 0 and pulp.clipboardState().serial != guest_change) return false;
    if (pulp.clipboardSet(clip_text[0..total])) guest_change = pulp.clipboardState().serial;
    pulp.print("host-agent: clipboard from the Mac, {d} bytes\n", .{total});
    return false;
}

/// Is there text copied here that the Mac does not have?
fn clipToSend() bool {
    const now = pulp.clipboardState();
    if (now.serial == guest_change) return false;
    sending_change = now.serial;
    sending_len = pulp.clipboardRead(0, &clip_text).len;
    sent_len = 0;
    if (sending_len == 0) guest_change = now.serial;
    return sending_len > 0;
}

/// The zone from a host snapshot: "timezone":"Europe\/Berlin" (the Mac
/// writes the slash escaped) and "utc_offset_seconds":3600.
fn takeZone(json: []const u8) void {
    const offset_key = "\"utc_offset_seconds\":";
    const at = (std.mem.indexOf(u8, json, offset_key) orelse return) + offset_key.len;
    var end = at;
    while (end < json.len and (json[end] == '-' or std.ascii.isDigit(json[end]))) end += 1;
    const seconds = std.fmt.parseInt(i32, json[at..end], 10) catch return;
    var name: [48]u8 = undefined;
    var len: usize = 0;
    const name_key = "\"timezone\":\"";
    if (std.mem.indexOf(u8, json, name_key)) |found| {
        for (json[found + name_key.len ..]) |c| {
            if (c == '"') break;
            if (c == '\\') continue;
            if (len == name.len) {
                len = 0;
                break;
            }
            name[len] = c;
            len += 1;
        }
    }
    const minutes = @divFloor(seconds, 60);
    if (minutes == zone_minutes and std.mem.eql(u8, name[0..len], zone_name[0..zone_name_len])) return;
    if (!pulp.timezoneSet(minutes, name[0..len])) return;
    zone_minutes = minutes;
    zone_name = name;
    zone_name_len = len;
    pulp.print("host-agent: time zone {s}, {d} minutes from UTC\n", .{ name[0..len], minutes });
}
var zone_minutes: ?i32 = null;
var zone_name: [48]u8 = undefined;
var zone_name_len: usize = 0;

export fn _start() callconv(.c) noreturn {
    var empty: [0]u8 = .{};
    if (io(2, &empty) < 0) {
        pulp.puts("host-agent: disabled (no opt-in bridge)\n");
        pulp.exit(0);
    }
    var token: [64]u8 = undefined;
    if (io(3, &token) != 64) pulp.exit(1);
    // Pointer and length checks must fail before consuming transport data.
    if (pulp.syscall3(110, 3, 0, 64) != -14 or pulp.syscall3(110, 0, 0, 513) != -22) pulp.exit(2);
    pulp.puts("host-agent: PASS invalid buffers rejected\n");
    if (pulp.syscall3(112, 2, 0, 16) != -14 or pulp.syscall3(112, 2, 0, 17) != -22 or pulp.syscall3(112, 0, 50, 103) != -13) pulp.exit(2);
    pulp.puts("host-agent: PASS sound mailbox bounds and authority\n");
    if (pulp.syscall3(111, 1, 0, 1) != -14 or pulp.syscall3(111, 1, 0, 4097) != -22) pulp.exit(2);
    var parser: wire.Decoder = .{};
    var epoch: i64 = -1;
    var id: u32 = 0;
    var method: u16 = 1;
    var pending = false;
    var failed = false;
    var deadline: u64 = 0;
    var next_send: u64 = 0;
    var snapshot_checked = false;
    // The Mac's time zone is asked for again once a minute: it travels, and
    // summer time begins and ends.
    var zone_next: u64 = 0;
    var zone_printed = false;
    var input: [512]u8 = undefined;
    var command: extern struct { id: u32, percent: u32, device: u32, kind: u32 } = undefined;
    var command_id: u32 = 0;
    var command_payload: [12]u8 = undefined;
    while (true) {
        const status = io(2, &empty);
        if (status < 0) {
            _ = pulp.syscall3(112, 4, 0, 0);
            _ = pulp.syscall3(111, 1, 0, 0);
            pulp.puts("host-agent: transport stopped\n");
            pulp.exit(1);
        }
        if (epoch != status >> 8) {
            _ = pulp.syscall3(112, 4, 0, 0);
            command_id = 0;
            _ = pulp.syscall3(111, 1, 0, 0);
            epoch = status >> 8;
            clipForget();
            parser.reset();
            id = 0;
            method = 1;
            pending = false;
            failed = false;
            next_send = 0;
            // Discard late data from the previous companion connection.
            while (io(0, &input) > 0) {}
        }
        const now = pulp.uptimeMs();
        if (status & 2 != 0 and !failed) {
            if (!pending and method >= 4 and command_id == 0 and pulp.syscall3(112, 2, @intFromPtr(&command), @sizeOf(@TypeOf(command))) == @sizeOf(@TypeOf(command))) {
                command_id = command.id;
                std.mem.writeInt(u32, command_payload[0..4], 1, .little);
                std.mem.writeInt(u32, command_payload[4..8], command.percent, .little);
                std.mem.writeInt(u32, command_payload[8..12], command.device, .little);
                // 6 volume, 7 brightness, 8 Wi-Fi power, 9 Bluetooth power.
                method = switch (command.kind) {
                    2 => 7,
                    3 => 8,
                    4 => 9,
                    else => 6,
                };
                next_send = 0;
            }
            if (!pending and now >= next_send) {
                if (if (method == 10 or method == 11) sendClipboard(method, id + 1) else send(method, id + 1, if (method == 1) &token else if (method >= 6 and method <= 9) &command_payload else "")) {
                    id += 1;
                    pending = true;
                    deadline = now + 5000;
                }
            }
            const n = io(0, &input);
            if (n > 0) for (input[0..@intCast(n)]) |byte| {
                const complete = parser.feed(byte) catch {
                    failed = true;
                    break;
                };
                if (complete) {
                    const h = wire.decode(parser.buffer[0..16]) catch unreachable;
                    if (!pending or (h.flags != 1 and !((method >= 6 and method <= 11) and h.flags == 2)) or h.method != method or h.request != id) {
                        failed = true;
                        break;
                    }
                    const payload = parser.buffer[16..parser.count];
                    // Clipboard text may hold anything; it is not printed.
                    if (method != 10) for (payload) |c| {
                        if (c < 32 or c > 126) {
                            failed = true;
                            break;
                        }
                    };
                    if (failed) break;
                    var more = false;
                    if (method == 10 or method == 11) {
                        if (h.flags == 2) {
                            clip_retry = now + 10_000;
                            mac_received = 0;
                            sending_len = 0;
                        } else if (method == 10) {
                            more = clipReceived(payload);
                        } else {
                            sent_len += @min(PIECE, sending_len - sent_len);
                            more = sent_len < sending_len;
                            if (!more) {
                                guest_change = sending_change;
                                pulp.print("host-agent: clipboard to the Mac, {d} bytes\n", .{sending_len});
                            }
                        }
                    }
                    if (method >= 6 and method <= 9) {
                        const outcome: i64 = if (h.flags == 1 and std.mem.eql(u8, payload, "{\"status\":\"applied\"}")) 0 else if (std.mem.indexOf(u8, payload, "permission_denied") != null) -13 else if (std.mem.indexOf(u8, payload, "unsupported") != null) -95 else if (std.mem.indexOf(u8, payload, "route_changed") != null) -116 else -5;
                        _ = pulp.syscall3(112, 3, command_id, @bitCast(outcome));
                        command_id = 0;
                        pulp.print("host-agent: device command result {d}\n", .{outcome});
                    }
                    if (method == 5) {
                        if (pulp.syscall3(111, 1, @intFromPtr(payload.ptr), payload.len) != payload.len) {
                            failed = true;
                            break;
                        }
                        if (!snapshot_checked) {
                            if (pulp.syscall3(111, 0, 0, 4096) != -14 or pulp.syscall3(111, 0, 0, 0) != -22) pulp.exit(2);
                            snapshot_checked = true;
                            pulp.puts("host-agent: PASS snapshot bounds and pointers rejected\n");
                        }
                    }
                    if (method == 1) pulp.puts("host-agent: authenticated\n");
                    if (method == 3) {
                        zone_next = now + 60_000;
                        takeZone(payload);
                    }
                    if (method == 2 or method == 5 or (method == 3 and !zone_printed)) {
                        if (method == 3) zone_printed = true;
                        pulp.puts(if (method == 2) "host-agent: capabilities " else if (method == 5) "host-agent: hardware " else "host-agent: snapshot ");
                        pulp.puts(payload);
                        pulp.puts("\n");
                    }
                    if (method == 4) pulp.puts("host-agent: pong\n");
                    pending = false;
                    parser.reset();
                    // Round and round: hardware, the clipboard both ways, a
                    // heartbeat; each about once a second. A long text goes
                    // on piece by piece, under the companion's 32 a second.
                    const answered = method;
                    if (!more) method = switch (answered) {
                        1, 2 => answered + 1,
                        3, 4, 6, 7, 8, 9 => 5,
                        5 => if (now >= clip_retry) 10 else 4,
                        10 => if (now >= clip_retry and clipToSend()) 11 else if (now >= zone_next) 3 else 4,
                        else => if (now >= zone_next) 3 else 4,
                    };
                    next_send = now + @as(u64, if (more) 45 else if (answered < 3) 0 else 330);
                }
            };
            if (pending and now > deadline) failed = true;
            if (failed) {
                _ = pulp.syscall3(112, 4, 0, 0);
                _ = pulp.syscall3(111, 1, 0, 0);
                pulp.puts("host-agent: session failed; waiting for reconnect\n");
            }
        }
        pulp.sleepMs(20);
    }
}
