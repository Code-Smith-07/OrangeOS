#!/usr/bin/env python3
"""Exercise the real desktop through QEMU, using disposable disk writes.

Build first with `zig build && ./scripts/mkdisk.sh`, then run this script.
Requires only Python's standard library and qemu-system-x86_64. Screenshots
and serial evidence are retained in a temporary directory printed on exit.
"""
import json
import os
import pathlib
import re
import socket
import subprocess
import sys
import tempfile
import time
from dataclasses import asdict
from vm_profile import resolve

ROOT = pathlib.Path(__file__).resolve().parents[1]

def arm_accel():
    """Apple's Hypervisor (or KVM) when the host is Arm, else emulation."""
    import platform
    if platform.machine() not in ("arm64", "aarch64"):
        return "tcg"
    if sys.platform == "darwin":
        out = subprocess.run(["qemu-system-aarch64", "-accel", "help"], capture_output=True, text=True).stdout
        return "hvf" if "hvf" in out else "tcg"
    return "kvm" if os.access("/dev/kvm", os.W_OK) else "tcg"


def machine(disk_path=None):
    """The QEMU command for the system under test. ORANGE_ARCH=arm64 runs
    the Arm64 build (zig build arm -Ddesktop-profile, scripts/mkdisk-arm.sh)
    with its paravirtual devices; the tests themselves are the same."""
    profile = resolve()
    if os.environ.get("ORANGE_ARCH", "x86_64") == "arm64":
        accel = os.environ.get("ORANGE_ARM_ACCEL") or arm_accel()
        return [
            "qemu-system-aarch64", "-M", "virt,gic-version=3", "-accel", accel,
            "-cpu", "max" if accel == "tcg" else "host", *profile.qemu_args(),
            "-global", "virtio-mmio.force-legacy=false", "-device", "virtio-gpu-device",
            "-drive", f"id=disk0,file={disk_path or ROOT / 'build/arm64-disk.img'},format=raw,if=none,snapshot=on",
            "-device", "virtio-blk-device,drive=disk0",
            "-netdev", "user,id=n0", "-device", "virtio-net-device,netdev=n0",
            "-device", "virtio-keyboard-device", "-device", "virtio-mouse-device",
            "-kernel", str(ROOT / "zig-out/bin/kernel-arm64.elf"),
            # For example "screen=2940x1848 zone=60,Europe/Berlin".
            *(["-append", os.environ["ORANGE_BOOTARGS"]] if os.environ.get("ORANGE_BOOTARGS") else []),
        ]
    return [
        "qemu-system-x86_64", "-M", "q35", *profile.qemu_args(),
        "-cdrom", str(ROOT / "build/orange.iso"), "-boot", "d",
        "-drive", f"id=disk0,file={disk_path or ROOT / 'build/disk.img'},format=raw,if=none,snapshot=on",
        "-device", "ahci,id=ahci", "-device", "ide-hd,drive=disk0,bus=ahci.0",
        "-netdev", "user,id=n0", "-device", "e1000,netdev=n0",
    ]


def arm_devices(extra_args):
    """On Arm, a disk the tests attach as a PC IDE drive becomes a virtio
    disk, the PC's HD Audio card a virtio sound card, and the bridge's PCI
    channel the memory-mapped one; everything else
    passes through unchanged."""
    if os.environ.get("ORANGE_ARCH", "x86_64") != "arm64":
        return list(extra_args)
    out = []
    for a in extra_args:
        if a == "intel-hda":
            out.pop()  # its "-device"
            continue
        a = re.sub(r"^ide-hd,drive=([^,]+),bus=ahci\.\d+$", r"virtio-blk-device,drive=\1", a)
        a = re.sub(r"^hda-output,audiodev=(.+)$", r"virtio-sound-device,audiodev=\1", a)
        a = re.sub(r"^virtio-serial-pci,id=(\w+),disable-modern=on,", r"virtio-serial-device,id=\1,", a)
        out.append(a)
    return out


def system_image():
    """(root filesystem folder, disk image, filesystem MiB) of the system
    under test, for tests that build a modified copy of the disk. The size
    is the built filesystem's own: a disk with the browser is larger."""
    if os.environ.get("ORANGE_ARCH", "x86_64") == "arm64":
        rootfs, disk, filesystem = "build/arm64-rootfs", "build/arm64-disk.img", "build/arm64-citrus.img"  # scripts/mkdisk-arm.sh
    else:
        rootfs, disk, filesystem = "build/rootfs", "build/disk.img", "build/citrus.img"  # scripts/mkdisk.sh
    return ROOT / rootfs, ROOT / disk, (ROOT / filesystem).stat().st_size >> 20


class Guest:
    def __init__(self, extra_args=(), disk_path=None):
        self.profile = resolve()
        self.output = pathlib.Path(tempfile.mkdtemp(prefix="orange-daybreak-"))
        self.serial = self.output / "serial.log"
        self.process = subprocess.Popen([
            *machine(disk_path),
            "-serial", f"file:{self.serial}", "-display", "none",
            "-qmp", f"unix:{self.output / 'qmp.sock'},server=on,wait=off",
            *arm_devices(extra_args),
            "-no-reboot", "-no-shutdown",
        ], stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(15)
        for _ in range(100):
            try:
                self.sock.connect(str(self.output / "qmp.sock"))
                break
            except (FileNotFoundError, ConnectionRefusedError):
                if self.process.poll() is not None:
                    raise RuntimeError(self.process.stderr.read().decode())
                time.sleep(.1)
        else:
            raise TimeoutError("QMP socket unavailable")
        self.stream = self.sock.makefile("rwb", buffering=0)
        self.stream.readline()
        self.command("qmp_capabilities")
        # Confirm actual machine resources; environment variables alone are
        # not evidence that a 4 GiB guest was started.
        memory = self.command("query-memory-size-summary")
        cpus = self.command("query-cpus-fast")
        if memory["base-memory"] != self.profile.ram_mib * 1024**2 or len(cpus) != self.profile.cpus:
            self.close()
            raise AssertionError(f"QEMU resources do not match {self.profile}: {memory}, {len(cpus)} CPUs")
        (self.output / "vm-profile.json").write_text(json.dumps({
            "requested": asdict(self.profile), "qmp_memory": memory,
            "qmp_cpu_count": len(cpus),
        }, indent=2) + "\n")
        print(f"PASS QEMU profile {self.profile.name}: {self.profile.ram_mib} MiB / {len(cpus)} CPUs", flush=True)
        self.x, self.y = 640, 400
        self.scale = 1

    def command(self, execute, arguments=None):
        request = {"execute": execute}
        if arguments is not None:
            request["arguments"] = arguments
        self.stream.write((json.dumps(request) + "\n").encode())
        while True:
            line = self.stream.readline()
            if not line:
                raise RuntimeError("QEMU disconnected")
            reply = json.loads(line)
            if "error" in reply:
                raise RuntimeError(reply["error"])
            if "return" in reply:
                return reply["return"]

    def monitor(self, cmd):
        return self.command("human-monitor-command", {"command-line": cmd})

    def log(self):
        return self.serial.read_text(errors="replace")

    def until(self, predicate, label, seconds=15, allow_panic=False):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            if predicate():
                print(f"PASS {label}", flush=True)
                return
            if not allow_panic and ("CPU EXCEPTION" in self.log() or "KERNEL PANIC" in self.log()):
                raise AssertionError(self.log()[-3000:])
            time.sleep(.1)
        raise AssertionError(f"Timed out: {label}\n{self.log()[-1800:]}")

    def move(self, x, y):
        # PS/2 packets carry bounded relative deltas. Let each small movement
        # drain before pressing a button, especially under software emulation.
        while (self.x, self.y) != (x, y):
            step = 96
            dx = max(-step, min(step, x - self.x))
            dy = max(-step, min(step, y - self.y))
            self.monitor(f"mouse_move {dx} {dy}")
            self.x += dx
            self.y += dy
            time.sleep(.12)
        time.sleep(.3)

    def click(self, x, y):
        self.move(x, y)
        self.monitor("mouse_button 1")
        time.sleep(.12)
        self.monitor("mouse_button 0")
        time.sleep(.4)

    def double(self, x, y):
        """A double click: two quick presses at one place."""
        self.move(x, y)
        for _ in range(2):
            self.monitor("mouse_button 1")
            time.sleep(.04)
            self.monitor("mouse_button 0")
            time.sleep(.06)
        time.sleep(.5)

    def key(self, key):
        self.monitor(f"sendkey {key}")
        time.sleep(.4)

    def screenshot(self, name):
        path = self.output / f"{name}.ppm"
        self.command("screendump", {"filename": str(path)})
        return path

    def pixel(self, x, y):
        path = self.screenshot("pixel-check")
        with path.open("rb") as f:
            assert f.readline().strip() == b"P6"
            width, height = map(int, f.readline().split())
            assert f.readline().strip() == b"255"
            x *= self.scale
            y *= self.scale
            assert 0 <= x < width and 0 <= y < height
            f.seek((y * width + x) * 3, 1)
            return tuple(f.read(3))

    def region(self,x,y,w,h):
        path = self.screenshot("region-check")
        with path.open("rb") as f:
            assert f.readline().strip() == b"P6"
            width, height = map(int,f.readline().split())
            assert f.readline().strip() == b"255"
            data = f.read()
        x,y,w,h = (v*self.scale for v in (x,y,w,h))
        assert x+w <= width and y+h <= height
        return b"".join(data[(yy*width+x)*3:(yy*width+x+w)*3] for yy in range(y,y+h))

    def close(self):
        try:
            self.command("quit")
        finally:
            self.stream.close()
            self.sock.close()
            try:
                self.process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.process.terminate()
                self.process.wait(timeout=5)


FRAME = re.compile(r"peel: frame (\d+) \w+ (-?\d+),(-?\d+) (\d+)x(\d+) content (-?\d+),(-?\d+)")


def frame_of(g, wid):
    """The window's latest frame (x, y, w, h) and content origin, from Peel."""
    found = [m for m in FRAME.finditer(g.log()) if int(m[1]) == wid]
    return tuple(int(v) for v in found[-1].groups()[1:]) if found else None


def button(g, wid, index):
    """Centre of a window button (0 close, 1 minimise, 2 zoom): the measured
    macOS positions, 14 points in and 20 apart (26 in a toolbar window)."""
    x, y, w, h, cx, cy = frame_of(g, wid)
    first = 26 if cy == y else 14
    return x + first + 20 * index, y + first


def main():
    g = Guest()
    print(f"Evidence: {g.output}", flush=True)
    try:
        g.until(lambda: "framebuffer:" in g.log(), "graphical startup", 30)
        g.screenshot("00-startup")
        g.until(lambda: '"Welcome"' in g.log() and "squeeze: window" in g.log(), "boot to desktop", 45)
        g.scale = 2 if "framebuffer: 2560x1600" in g.log() else 1
        g.until(lambda: "wall clock UTC" in g.log(), "hardware wall clock available")
        epoch = int(re.search(r"wall clock UTC (\d+)", g.log())[1])
        assert abs(epoch-time.time()) < 90, "RTC differs from host UTC by more than 90 seconds"
        print(f"PASS wall time matches host; backing scale {g.scale}x", flush=True)
        time.sleep(1)
        g.screenshot("01-desktop")
        # Dark Terminal corners must not expose the old near-white frame
        # undercoat. The Coastal backdrop itself has a high blue channel, so
        # test neutral-white wedges rather than an individual RGB channel.
        term = int(re.search(r'peel: window (\d+) "Terminal', g.log())[1])
        tx, ty, tw, th, *_ = frame_of(g, term)
        for x in (tx, tx + tw - 14):
            corner = g.region(x, ty + th - 25, 14, 13)
            assert not any(all(c > 235 for c in corner[i:i+3]) for i in range(0,len(corner),3)), "pale frame wedge at Terminal lower corner"
        print("PASS rounded Terminal corners have no pale undercoat", flush=True)
        if "--panic" not in sys.argv:
            bar = g.region(1050,10,210,18)
            g.until(lambda: g.region(1050,10,210,18) != bar,"menu clock ticks on screen",5)
            if g.scale == 2:
                letters = g.region(42,10,90,18)
                stride = 180*3
                assert any(letters[y*stride+x*3:y*stride+x*3+3] != letters[y*stride+(x+1)*3:y*stride+(x+1)*3+3]
                           for y in range(36) for x in range(0,180,2)), "text is only pixel-doubled"
                print("PASS text contains native 2x detail",flush=True)
        if "--panic" in sys.argv:
            g.until(lambda: "System halted. Reboot required." in g.log(), "deliberate late panic", 45, allow_panic=True)
            assert "Log leading up to the failure" in g.log()
            assert g.pixel(0, 0) == (16, 11, 6), "panic did not reclaim the graphical framebuffer"
            g.screenshot("08-panic-replay")
            return
        terminal_id = int(re.search(r'peel: window (\d+) "Terminal', g.log())[1])
        # Repeated small cursor damage over real glass must reproduce the
        # same pixels after the pointer leaves, not accumulate blur or trails.
        g.key("f4")
        g.move(870, 610)
        time.sleep(.5)
        glass = g.region(930, 302, 280, 90)
        cursor_backdrop = g.region(1100, 362, 20, 20)
        for _ in range(2):
            g.move(1100, 362)
            g.until(lambda: g.region(1100, 362, 20, 20) != cursor_backdrop,
                    "pointer visibly enters frosted panel")
            g.move(870, 610)
            g.until(lambda: g.region(1100, 362, 20, 20) == cursor_backdrop,
                    "pointer leaves no trail on glass")
        g.until(lambda: g.region(930, 302, 280, 90) == glass,
                "frosted panel remains stable after cursor redraws")
        g.screenshot("12-frosted-panel")
        g.key("esc")
        base = g.pixel(200, 250)
        g.click(*button(g, terminal_id, 1))
        g.until(lambda: f"minimized window {terminal_id}" in g.log(), "yellow button minimizes terminal")
        g.until(lambda: g.pixel(200, 250) != base, "minimize repaint")
        g.click(368, 732)
        g.until(lambda: g.pixel(200, 250) == base, "dock restore repaint")
        print("PASS dock restores existing terminal", flush=True)
        g.click(*button(g, terminal_id, 2))
        g.until(lambda: f"zoom window {terminal_id} = 1" in g.log(), "green button zooms terminal")
        # The terminal is resizable: it is redrawn at the zoomed size.
        g.until(lambda: re.search(rf"peel: frame {terminal_id} resized 8,36 ", g.log()), "terminal redrawn zoomed")
        time.sleep(.5)
        g.screenshot("02-zoom")
        g.click(*button(g, terminal_id, 2))
        g.until(lambda: f"zoom window {terminal_id} = 0" in g.log(), "green button restores geometry")
        g.click(444, 732)
        g.until(lambda: '"Clock"' in g.log(), "dock launches Clock")
        g.click(444, 732)
        g.click(444, 732)
        assert len(re.findall(r'peel: window \d+ "Clock"', g.log())) == 1
        print("PASS repeated dock clicks keep one Clock", flush=True)
        g.screenshot("03-clock")
        clock_id = int(re.findall(r'peel: window (\d+) "Clock"', g.log())[-1])
        g.click(*button(g, clock_id, 0))
        g.until(lambda: "clock: closed" in g.log(), "Clock close control")
        g.click(520, 732)
        g.until(lambda: '"About Orange OS"' in g.log(), "dock launches About")
        about_id = int(re.search(r'peel: window (\d+) "About', g.log())[1])
        # Zoom About and exercise a client button in transformed coordinates.
        time.sleep(.5)
        g.click(*button(g, about_id, 2))
        g.until(lambda: f"zoom window {about_id} = 1" in g.log(), "About zoom")
        # A fixed-size window zooms by scaling: Done (336,300 of 420x338)
        # lands in the zoomed content area (the work area less the frame).
        zx, zy, zw, zh = 8, 36 + 28, 1264 - 2, 678 - 28 - 1
        g.click(zx + 1 + 336 * zw // 420, zy + 300 * zh // 338)
        g.until(lambda: f'closed window {about_id} "About Orange OS"' in g.log(), "scaled About Done hit testing")
        g.key("f11")
        g.until(lambda: g.pixel(200,250) != base, "show desktop repaint")
        empty = g.pixel(200, 250)
        assert empty != base
        g.screenshot("04-wallpaper")
        g.key("f11")
        g.until(lambda: g.pixel(200,250) == base, "restore desktop repaint")
        assert g.pixel(200, 250) == base
        print("PASS show/restore desktop", flush=True)
        g.key("f3")
        g.screenshot("05-overview")
        g.key("esc")
        g.key("f4")
        before = g.pixel(30, 500)
        coastal_bar = g.pixel(700, 10)
        g.click(1080, 183)
        g.until(lambda: "theme 1 Citrus Atelier" in g.log(), "Citrus Atelier theme")
        g.until(lambda: g.pixel(30, 500) != before, "Citrus wallpaper repaint")
        assert g.pixel(700, 10) != coastal_bar, "Citrus shell chrome did not change"
        citrus = g.pixel(30, 500)
        citrus_bar = g.pixel(700, 10)
        g.screenshot("06-citrus-theme")
        g.click(1188, 183)
        g.until(lambda: "theme 2 Midnight Aurora" in g.log(), "Midnight Aurora theme")
        g.until(lambda: g.pixel(30, 500) != citrus, "Aurora wallpaper repaint")
        assert g.pixel(700, 10) != citrus_bar and max(g.pixel(700, 10)) < 70, "Aurora dark shell chrome did not change"
        g.screenshot("06-aurora-theme")
        g.click(1150, 10)
        g.until(lambda: "desktop: calendar offset 0" in g.log(), "calendar opens")
        # Sample the empty gap below the date tile, not (950,80): that point
        # intersects weekday text on some dates (notably Friday).
        g.until(lambda: max(g.region(1224, 158, 8, 8)) < 100, "Aurora calendar uses dark material")
        g.screenshot("06-aurora-calendar")
        g.key("esc")
        g.key("f4")
        g.click(970, 183)
        g.until(lambda: "theme 0 Coastal Glass" in g.log(), "Coastal Glass theme")
        g.until(lambda: g.pixel(30, 500) == before, "Coastal wallpaper repaint")
        assert g.pixel(700, 10) == coastal_bar, "Coastal chrome did not restore"
        g.screenshot("06-coastal-theme")
        g.key("esc")
        g.screenshot("07-final")
        # Minimized apps remain selectable from window overview.
        g.click(*button(g, terminal_id, 1))
        g.until(lambda: g.pixel(200, 250) != base, "minimized for overview")
        g.key("f3")
        startup_windows = re.findall(r'peel: window \d+ "([^"]+)"', g.log())[:2]
        terminal_index = next(i for i,title in enumerate(startup_windows) if title.startswith("Terminal"))
        g.click(450+310*terminal_index, 216)
        g.until(lambda: g.pixel(200, 250) == base, "overview restores minimized window")
        # Closing Welcome must not immediately respawn it; its dock icon does.
        welcome_id = int(re.search(r'peel: window (\d+) "Welcome"', g.log())[1])
        g.click(*button(g, welcome_id, 0))
        g.until(lambda: f'closed window {welcome_id} "Welcome"' in g.log(), "Welcome closes")
        time.sleep(1)
        assert len(re.findall(r'peel: window \d+ "Welcome"', g.log())) == 1
        g.click(292, 732)
        g.until(lambda: len(re.findall(r'peel: window \d+ "Welcome"', g.log())) == 2, "Welcome relaunches from dock")
        # A close press followed by dragging off the control cancels the close.
        g.move(*button(g, terminal_id, 0))
        g.monitor("mouse_button 1")
        time.sleep(.15)
        g.move(250, 250)
        g.monitor("mouse_button 0")
        time.sleep(.5)
        assert f'closed window {terminal_id} "Terminal' not in g.log()
        print("PASS dragging off close cancels it", flush=True)
        # Drag a real window, then restore its original location.
        g.move(360, 131)
        g.monitor("mouse_button 1")
        time.sleep(.15)
        g.move(410, 181)
        g.monitor("mouse_button 0")
        g.until(lambda: g.pixel(200, 160) != (32, 35, 56), "window drag repaints old position")
        g.move(410, 181)
        g.monitor("mouse_button 1")
        time.sleep(.15)
        g.move(360, 131)
        g.monitor("mouse_button 0")
        g.until(lambda: g.pixel(200, 250) == base, "window drag returns content")
        # A live client behind a held drag must invalidate the backdrop cache.
        # Move Terminal left so the entire clock is exposed, without releasing.
        clock_count = len(re.findall(r'peel: window \d+ "Clock"', g.log()))
        g.click(444,732)
        g.until(lambda: len(re.findall(r'peel: window \d+ "Clock"', g.log())) > clock_count, "Clock reopens for drag-cache test")
        g.move(360,131)
        g.monitor("mouse_button 1")
        time.sleep(.2)
        g.move(40,131)
        clock_pixels = g.region(500,510,280,65)
        g.until(lambda: g.region(500,510,280,65) != clock_pixels, "background Clock stays live during held drag", 5)
        g.move(360,131)
        g.monitor("mouse_button 0")
        g.until(lambda: g.pixel(200,250) == base, "drag-cache release restores content")
        clock_id = int(re.findall(r'peel: window (\d+) "Clock"', g.log())[-1])
        g.click(800,409)
        g.click(*button(g, clock_id, 0))
        # Files reads the real guest VFS; Trash is an honest read-only folder.
        g.click(216,732)
        g.until(lambda: '"Files"' in g.log() and 'files: listed /:' in g.log(),"Files launches and lists root")
        files_id=int(re.search(r'peel: window (\d+) "Files"',g.log())[1])
        g.screenshot("09-files-grid")
        fx, fy = frame_of(g, files_id)[4:6]
        # The view switcher's two 32-point segments end 16 points from the right.
        g.click(fx + 680 - 16 - 16, fy + 26)
        g.until(lambda: 'files: view list' in g.log(), "Files switches to list view")
        g.screenshot("09-files-list")
        g.click(fx + 680 - 16 - 48, fy + 26)
        g.until(lambda: 'files: view grid' in g.log(), "Files switches back to grid view")
        g.click(330,320)
        g.until(lambda: 'files: listed /etc:' in g.log(),"Files browses System")
        # Folders come first: /etc/ssl, then the TLS trust store in it.
        # A click selects; a double click opens; Space is Quick Look.
        g.click(520,298)
        assert 'files: listed /etc/ssl:' not in g.log(), "a single click opened a folder"
        g.double(520,298)
        g.until(lambda: 'files: listed /etc/ssl:' in g.log(),"Files opens a folder")
        g.click(520,298)
        g.key("spc")
        g.until(lambda: 'files: preview /etc/ssl/cert.pem' in g.log(),"Files previews real text")
        time.sleep(1)
        g.screenshot("09-files-preview")
        # Back closes preview first; each further Back returns one folder.
        back = (fx + 180 + 16 + 16, fy + 26)
        g.click(*back)
        g.click(*back)
        g.click(*back)
        g.until(lambda: g.log().count('files: listed /:')==2,"Files Back returns to root")
        g.click(*button(g, files_id, 0))
        g.until(lambda: f'closed window {files_id} "Files"' in g.log(),"Files closes")
        g.click(1076,732)
        g.until(lambda: '"Trash"' in g.log() and 'files: listed /Trash: 0 entries' in g.log(),"Trash opens its actual empty folder")
        g.click(1076,732)
        assert len(re.findall(r'peel: window \d+ "Trash"',g.log()))==1
        time.sleep(1)
        g.screenshot("10-trash")
        trash_id=int(re.search(r'peel: window (\d+) "Trash"',g.log())[1])
        g.click(*button(g, trash_id, 0))
        g.until(lambda: f'closed window {trash_id} "Trash"' in g.log(),"Trash closes")
        # Welcome uses the shared icon system and opens real Appearance.
        g.click(1000,477)
        g.until(lambda: 'desktop: requested panel 6' in g.log(),"Welcome opens Appearance")
        time.sleep(1)
        g.screenshot("11-welcome-appearance")
        g.key("esc")
        assert "CPU EXCEPTION" not in g.log()
        print("Desktop interaction checks passed.", flush=True)
    finally:
        g.close()


if __name__ == "__main__":
    main()
