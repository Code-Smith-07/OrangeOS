//! The sound card behind /dev/audio: HD Audio on a PC, virtio-sound on an
//! Arm virtual machine. Both take 48 kHz, 16-bit stereo PCM.

const hda = @import("hda.zig");
const virtio_sound = @import("../virtio/sound.zig");

pub const WriteError = hda.WriteError || virtio_sound.WriteError;

pub fn isPresent() bool {
    return hda.isPresent() or virtio_sound.isPresent();
}

pub fn queuedBytes() u64 {
    return if (virtio_sound.isPresent()) virtio_sound.queuedBytes() else hda.queuedBytes();
}

pub fn writeStream(data: []const u8, nonblock: bool) WriteError!usize {
    if (virtio_sound.isPresent()) return virtio_sound.writeStream(data, nonblock);
    return hda.writeStream(data, nonblock);
}
