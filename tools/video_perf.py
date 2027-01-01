#!/usr/bin/env python3
"""How smoothly Orange Browser plays a 1080p60 video on Arm, and what the
processors do meanwhile (docs/design/015, stage A6).

Build: zig build arm -Dwpe-probes -Ddesktop-profile -Dcpu-profile -Dwpe-symbols
       ORANGE_WPE_PROBES=1 ORANGE_BROWSER_CONSOLE=1 scripts/mkdisk-arm.sh

The clip is made here once with ffmpeg (build/test-media, not in Git) and
served by the HTTPS fixture on this Mac, so runs are alike and no website is
asked. The video is shown at YouTube's default size, on a 2x screen. Prints
the frames shown and dropped, film time against real time, and, with
-Dcpu-profile, the busiest programs and functions.

Options: --codec vp9|h264, --size 1920x1080, --rate 60, --cpus 4,
--seconds 10, --shown 688x387, --maximised, --top 25, --keep-samples FILE,
--check (a pass or fail instead of a report).
"""
import argparse
import bisect
import collections
import json
import os
import pathlib
import re
import struct
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(__file__))
ROOT = pathlib.Path(__file__).resolve().parents[1]
KERNEL = ROOT / "zig-out/bin/kernel-arm64.elf"
BIN = ROOT / "zig-out/arm64/bin"
KERNEL_BASE, KERNEL_PHYS = 0xFFFF_FFFF_8000_0000, 0x4020_0000  # arch/aarch64/cpu.zig

# Fed through Media Source Extensions, as YouTube does it.
PAGE = """<!DOCTYPE html><html><head><meta charset='utf-8'><title>perf</title></head>
<body style='margin:0;background:#fff'><video id='v' style='display:block' width='%d' height='%d'></video><p>1080p test</p><script>
const v=document.getElementById('v'),type='%s';
// Said several times: another program's log line may cut one in two.
const say=t=>{for(let i=0;i<6;i++)setTimeout(()=>console.log('PERF<'+t+'>'),i*250)};
(async()=>{const m=new MediaSource();v.src=URL.createObjectURL(m);await new Promise(r=>m.addEventListener('sourceopen',r,{once:true}));
const b=m.addSourceBuffer(type),t=performance.now(),d=await (await fetch('/media/%s')).arrayBuffer();
for(let at=0;at<d.byteLength;at+=1<<20){b.appendBuffer(d.slice(at,at+(1<<20)));await new Promise(r=>b.addEventListener('updateend',r,{once:true}));}
m.endOfStream();say('ready')})().catch(e=>{say('error '+e)});
document.body.onclick=()=>{v.play().then(()=>{setTimeout(()=>{const q0=v.getVideoPlaybackQuality(),t0=performance.now(),c0=v.currentTime;
say('measuring');setTimeout(()=>{const q=v.getVideoPlaybackQuality();
say(JSON.stringify({film:v.currentTime-c0,wall:(performance.now()-t0)/1000,total:q.totalVideoFrames-q0.totalVideoFrames,dropped:q.droppedVideoFrames-q0.droppedVideoFrames,w:v.videoWidth,h:v.videoHeight}))},%d)},2000)})};
</script></body></html>"""
TYPES = {"vp9": 'video/webm; codecs="vp9,opus"', "h264": 'video/mp4; codecs="avc1.64002a,mp4a.40.2"'}


def clip(codec, size, rate, seconds):
    """Moving detail at the bit rate YouTube uses, with a tone."""
    out = ROOT / "build/test-media" / f"perf-{codec}-{size}-{rate}-{seconds}.{'webm' if codec == 'vp9' else 'mp4'}"
    if not out.exists():
        out.parent.mkdir(parents=True, exist_ok=True)
        video = (["-c:v", "libvpx-vp9", "-b:v", "5M", "-deadline", "realtime", "-cpu-used", "7", "-row-mt", "1", "-tile-columns", "2", "-g", "300"]
                 if codec == "vp9" else ["-c:v", "libx264", "-b:v", "5M", "-preset", "fast", "-g", "300", "-movflags", "frag_keyframe+empty_moov+default_base_moof"])
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi", "-i", f"testsrc2=s={size}:r={rate},noise=alls=6:allf=t",
                        "-f", "lavfi", "-i", "sine=frequency=523:sample_rate=48000", "-t", str(seconds), "-pix_fmt", "yuv420p", *video,
                        "-c:a", "libopus" if codec == "vp9" else "aac", "-b:a", "128k", str(out)], check=True)
    return out


class Symbols:
    def __init__(self, path):
        self.at, self.names = [], []
        if not path.exists():
            return
        rows = []
        for line in subprocess.run(["nm", "-n", str(path)], capture_output=True, text=True).stdout.splitlines():
            part = line.split(None, 2)
            if len(part) == 3 and part[1] in "tTwW" and not part[2].startswith("$"):
                rows.append((int(part[0], 16), part[2]))
        self.at, self.names = [r[0] for r in rows], [r[1] for r in rows]

    def name(self, pc):
        i = bisect.bisect(self.at, pc) - 1
        return self.names[i] if i >= 0 else hex(pc)


def demangle(names):
    out = subprocess.run(["c++filt", "-n"], input="\n".join(names), capture_output=True, text=True).stdout.splitlines()
    return dict(zip(names, out))


def report_samples(raw, count, cpus, top):
    rows = []
    for i in range(count):
        pc, lr, name, cpu = struct.unpack_from("<QQ15sB", raw, i * 32)
        rows.append((pc, name.split(b"\0")[0].decode(errors="replace"), cpu))
    programs = collections.Counter(name for _, name, _ in rows)
    total = len(rows)
    print(f"\nProcessors: {total} samples, {total / cpus / 1000:.1f} s of {cpus}")
    for name, n in programs.most_common(9):
        print(f"  {n / total * cpus * 100:6.0f}% of one processor  {name}")
    symbols = {"kernel": Symbols(KERNEL)}
    where = collections.Counter()
    for pc, name, _ in rows:
        if name.startswith("idle"):
            continue
        if pc >= KERNEL_BASE:
            where[(name, "kernel: " + symbols["kernel"].name(pc))] += 1
            continue
        short = pathlib.PurePath(name).name
        if short not in symbols:
            path = next((p for p in BIN.iterdir() if p.name[:15] == short[:15]), BIN / short)
            symbols[short] = Symbols(path)
        where[(name, symbols[short].name(pc) if pc < 0x4000_0000 else "code compiled at run time")] += 1
    nice = demangle([k[1] for k, _ in where.most_common(top)])
    print("Busiest functions (percent of one processor):")
    for (name, symbol), n in where.most_common(top):
        print(f"  {n / total * cpus * 100:5.1f}%  {pathlib.PurePath(name).name[:16]:16} {nice.get(symbol, symbol)[:110]}")


class Profiler:
    """The kernel's -Dcpu-profile samples between start() and stop()."""

    COUNT = 1 << 17  # kernel/sched/profile.zig

    def __init__(self, guest, work):
        self.guest, self.work = guest, pathlib.Path(work)
        table = subprocess.run(["nm", str(KERNEL)], capture_output=True, text=True).stdout
        self.at = {m[2]: int(m[1], 16) - KERNEL_BASE + KERNEL_PHYS for m in re.finditer(r"^([0-9a-f]+) \w (cpu_profile_\w+)$", table, re.M)}
        self.raw = b""

    def _read(self, name, size):
        file = self.work / name
        self.guest.command("pmemsave", {"val": self.at[name], "size": size, "filename": str(file)})
        return file.read_bytes()

    def _taken(self):
        return struct.unpack("<Q", self._read("cpu_profile_taken", 8))[0] if self.at else 0

    def start(self):
        self.before = self._taken()

    def stop(self):
        after = self._taken()
        if after > self.before:
            whole = self._read("cpu_profile_samples", self.COUNT * 32)
            self.raw = b"".join(whole[(i % self.COUNT) * 32:(i % self.COUNT) * 32 + 32] for i in range(max(self.before, after - self.COUNT), after))

    THREAD = "<IIII16sQQ3Q28Q"

    def threads(self, program="WPEWebProcess"):
        """Every thread of `program` and the calls it is in, as text."""
        size = struct.calcsize(self.THREAD)
        count = struct.unpack("<Q", self._read("cpu_profile_thread_count", 8))[0]
        raw = self._read("cpu_profile_threads", size * max(count, 1))
        symbols = Symbols(next(p for p in BIN.iterdir() if p.name[:15] == program[:15]))
        out = []
        for i in range(count):
            tid, pid, state, depth, name, channel, call, *rest = struct.unpack_from(self.THREAD, raw, i * size)
            if not name.split(b"\0")[0].decode(errors="replace").endswith(program[:15]):
                continue
            places = [symbols.name(pc) if pc < 0x4000_0000 else hex(pc) for pc in rest[3:3 + depth]]
            nice = demangle(places)
            out.append(f"thread {tid} of {pid}: {['ready', 'running', 'waiting'][min(state, 2)]}, call {call} ({', '.join(hex(a) for a in rest[:3])})\n" +
                       "\n".join("    " + nice.get(p, p)[:150] for p in places))
        return out

    def connections(self):
        """Every TCP connection, with what is waiting in it."""
        states = "closed syn_sent established fin_wait_1 fin_wait_2 closing time_wait close_wait last_ack".split()
        count = struct.unpack("<Q", self._read("cpu_profile_connection_count", 8))[0]
        raw = self._read("cpu_profile_connections", 32 * max(count, 1))
        out = []
        for i in range(count):
            local, remote, state, a, b, c, d, unread, unsent, attached, _, window = struct.unpack_from("<HHI4B5I", raw, i * 32)
            out.append(f"{local} to {a}.{b}.{c}.{d}:{remote} {states[state]}: {unread} unread, {unsent} unacknowledged, window {window}" + ("" if attached else ", closed by the program"))
        return out

    def report(self, cpus, top):
        if self.raw:
            report_samples(self.raw, len(self.raw) // 32, cpus, top)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--codec", choices=("vp9", "h264"), default="vp9")
    ap.add_argument("--size", default="1920x1080")
    ap.add_argument("--shown", type=lambda v: tuple(int(n) for n in v.split("x")), default=(688, 387), help="size on the page, in points")
    ap.add_argument("--maximised", action="store_true", help="zoom the browser window first")
    ap.add_argument("--check", action="store_true", help="fail unless it was smooth")
    ap.add_argument("--rate", type=int, default=60)
    ap.add_argument("--cpus", type=int, default=4)
    ap.add_argument("--seconds", type=int, default=10)
    ap.add_argument("--top", type=int, default=25)
    ap.add_argument("--keep-samples")
    args = ap.parse_args()
    os.environ.update(ORANGE_ARCH="arm64", ORANGE_WPE_PROBES="1", ORANGE_VM_CPUS=str(args.cpus))
    import runtime_smoke
    import browser_smoke as b
    from audio_smoke import windows, WINDOW_MS
    from desktop_smoke import Guest
    media = clip(args.codec, args.size, args.rate, args.seconds + 8)
    runtime_smoke.MEDIA = media.parent
    runtime_smoke.HttpsFixture.VIDEO = (PAGE % (*args.shown, TYPES[args.codec], media.name, args.seconds * 1000)).encode()
    https = runtime_smoke.https_server()
    work = pathlib.Path(tempfile.mkdtemp(prefix="orange-video-"))
    recording = work / "out.wav"
    g = Guest(extra_args=("-audiodev", f"wav,id=snd0,path={recording},out.frequency=48000", "-device", "intel-hda", "-device", "hda-output,audiodev=snd0"))
    try:
        g.until(lambda: '"Welcome"' in g.log() and "squeeze: window" in g.log(), "boot to desktop", 90)
        g.scale = 2
        time.sleep(1)
        # Positions are for a 1280 x 800 desktop; a larger one (ORANGE_BOOTARGS
        # "screen=2940x1848") has its dock lower and its windows centred.
        width, height = (int(n) // 2 for n in re.search(r"peel: (\d+)x(\d+),", g.log()).groups())
        right, down = (width - 1280) // 2, max(0, (height - 800) // 2 - 38)  # the browser opens below the menu bar
        g.x, g.y = width // 2, height // 2  # where Peel puts the pointer

        def click(x, y):
            g.click(x + right, y + down)
        g.click(b.DOCK_BROWSER[0] + right, b.DOCK_BROWSER[1] + height - 800)
        g.until(lambda: b.loads(g, "file:///share/browser/start.html") >= 1, "the browser starts", 120)
        if args.maximised:
            click(600, 50)
            time.sleep(0.15)
            click(600, 50)  # a double click on the empty part of the tab strip zooms
            time.sleep(1.5)
            right = down = 0  # now at the top left
        click(*b.ADDRESS)
        b.typed(g, "10.0.2.2:38459/video.html")
        g.key("ret")
        g.until(lambda: "PERF<ready>" in g.log() or "PERF<error" in g.log(), "the video is ready", 60)
        assert "PERF<error" not in g.log(), re.findall(r"PERF<error.*", g.log())
        time.sleep(1)
        click(330, 300)
        g.until(lambda: "PERF<measuring>" in g.log(), "the video plays", 60)
        mark = len(g.log())
        profiler = Profiler(g, work)
        profiler.start()
        g.until(lambda: re.search(r"PERF<\{[^<>\n]*\}>", g.log()), "the measurement ends", args.seconds * 6 + 30)
        profiler.stop()
        g.screenshot("video")
        stats = json.loads(re.search(r"PERF<(\{[^<>\n]*\})>", g.log())[1])
        shown = [int(n) for n in re.findall(r"orange-browser: frames (\d+) in 5 s", g.log()[mark:])]
        g.monitor("stop")
    finally:
        g.close()
        https.shutdown()
    print(f"\n{args.codec} {stats['w']}x{stats['h']} at {args.rate}: {stats['film']:.1f} s of film in {stats['wall']:.1f} s ({stats['film'] / stats['wall'] * 100:.0f}%)")
    print(f"Decoded {stats['total'] / stats['wall']:.1f} a second, of which dropped {stats['dropped'] / stats['wall']:.1f}")
    if shown:
        print(f"Reached the browser's window: {max(shown) / 5:.1f} a second (best 5 s), per 5 s: {shown}")
    loud = [rms > 200 for rms, _ in windows(recording)] if recording.stat().st_size > 1000 else []
    if any(loud):
        playing = loud[loud.index(True):len(loud) - loud[::-1].index(True)]
        quiet = len(playing) - sum(playing)
        print(f"Sound: {len(playing) * WINDOW_MS / 1000:.1f} s, silent for {quiet * WINDOW_MS} ms of it")
    if args.keep_samples:
        pathlib.Path(args.keep_samples).write_bytes(profiler.raw)
    profiler.report(args.cpus, args.top)
    print(f"Evidence: {g.output}")
    if args.check:
        smooth = stats["film"] / stats["wall"] > 0.99 and stats["total"] / stats["wall"] > args.rate * 0.97 and stats["dropped"] <= args.rate * 0.05
        print("PASS the video played smoothly" if smooth else "FAIL the video was not smooth")
        raise SystemExit(0 if smooth else 1)


if __name__ == "__main__":
    main()
