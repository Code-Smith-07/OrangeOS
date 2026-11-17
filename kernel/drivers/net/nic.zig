//! The network card the stack talks to: the e1000 on a PC, virtio-net on
//! an Arm virtual machine. Whichever was found first answers.

const e1000 = @import("e1000.zig");
const virtio_net = @import("../virtio/net.zig");
const console = @import("../../console.zig");

pub const Error = e1000.Error || virtio_net.Error;

fn virtio() bool {
    return virtio_net.isPresent() and !e1000.isPresent();
}

/// Look for a card. virtio-net is found earlier, by the Arm device scan.
pub fn init() Error!bool {
    if (virtio_net.isPresent()) return true;
    return e1000.init();
}

pub fn isPresent() bool {
    return e1000.isPresent() or virtio_net.isPresent();
}
pub fn model() []const u8 {
    return if (virtio()) virtio_net.model() else e1000.model();
}
pub fn macAddress() [6]u8 {
    return if (virtio()) virtio_net.macAddress() else e1000.macAddress();
}
pub fn linkUp() bool {
    return if (virtio()) virtio_net.linkUp() else e1000.linkUp();
}
pub fn send(frame: []const u8) Error!void {
    return if (virtio()) virtio_net.send(frame) else e1000.send(frame);
}
pub fn receive(out: []u8) ?usize {
    return if (virtio()) virtio_net.receive(out) else e1000.receive(out);
}
pub fn report() void {
    if (!virtio()) return e1000.report();
    const m = virtio_net.macAddress();
    console.print("[ ok ] net: virtio-net, MAC {x:0>2}:{x:0>2}:{x:0>2}:{x:0>2}:{x:0>2}:{x:0>2}, link {s}\n", .{
        m[0], m[1], m[2], m[3], m[4], m[5], if (virtio_net.linkUp()) "up" else "down",
    });
}
