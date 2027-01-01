#!/usr/bin/env python3
"""Copy on the Mac, paste in OrangeOS, and back (docs/design/014, M10).

Build: zig build -Ddesktop-profile && scripts/mkdisk.sh   (ORANGE_ARCH=arm64:
       zig build arm -Ddesktop-profile && scripts/mkdisk-arm.sh)
With ORANGE_WPE_PROBES=1 and a browser image, Orange Browser too.

The Mac's clipboard is a stand-in here (tools/settings_smoke.py's companion
with methods 10 and 11), so the person's own is never read or changed; the
real companion's side has its own tests (swift test --package-path
host/macos).

  1. Text copied on the Mac is pasted in Text Editor; copied again there it
     reaches the Mac byte for byte: accents, a long text in many pieces.
  2. A selection made with the mouse in the Terminal reaches the Mac, and
     the Mac's text is typed into the shell by Paste.
  3. The newest copy wins on both sides, and nothing goes round in circles.
  4. Without permission nothing passes; it starts again once allowed.
"""
import os
import pathlib
import re
import secrets
import struct
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(__file__))
import settings_smoke as s  # noqa: E402
from desktop_smoke import frame_of  # noqa: E402

LONG = "".join(f"Line {i}: Größe, naïve, plain text.\n" for i in range(900))


class Mac(s.StandInCompanion):
    def __init__(self, path, token):
        super().__init__(path, token)
        self.allowed = True
        self.change, self.text, self.own = 1, b"", 1
        self.incoming, self.received = b"", []
        self.reads = 0

    def copy(self, text):
        self.text, self.change = text.encode(), self.change + 1

    def reply(self, method, request, payload):
        if method in (10, 11) and not self.allowed:
            return 2, {"error": "permission_denied"}
        if method == 10:
            known, offset = struct.unpack("<II", payload)
            self.reads += 1
            if offset == 0 and (known == self.change or self.own == self.change):
                return 1, struct.pack("<II", self.change, 0)
            return 1, struct.pack("<II", self.change, len(self.text)) + self.text[offset:offset + 4000]
        if method == 11:
            total, offset = struct.unpack("<II", payload[:8])
            self.incoming = (b"" if offset == 0 else self.incoming) + payload[8:]
            if len(self.incoming) < total:
                return 1, {"status": "more"}
            self.received.append(self.incoming.decode())
            self.text, self.change = self.incoming, self.change + 1
            self.own = self.change
            return 1, {"status": "applied"}
        return super().reply(method, request, payload)


def main():
    work = pathlib.Path(tempfile.mkdtemp(prefix="orange-clipboard-", dir="/tmp"))
    image = work / "data.img"
    subprocess.run([sys.executable, str(s.ROOT / "tools/mkdata.py"), str(image), "--size-mib", "64"], check=True, stdout=subprocess.DEVNULL)
    token = secrets.token_hex(32).encode()
    token_file = work / "key"
    token_file.write_bytes(token)
    token_file.chmod(0o600)
    browser = os.environ.get("ORANGE_WPE_PROBES") == "1"
    if browser:
        import runtime_smoke
        runtime_smoke.https_server()
    g, channel = s.boot(work, image, token_file)
    mac = Mac(str(channel), token)
    mac.start()

    def count(what):
        return len(re.findall(what, g.log()))

    def to_guest(text):
        n = count(r"clipboard from the Mac")
        mac.copy(text)
        g.until(lambda: count(r"clipboard from the Mac") > n, "the Mac's text arrives", 30)

    def expect(test, label, seconds=30):
        g.until(lambda: test(), label, seconds)
    try:
        g.until(lambda: '"Welcome"' in g.log() and "squeeze: window" in g.log(), "boot to desktop", 90)
        g.until(lambda: "host-agent: authenticated" in g.log(), "the companion connects", 30)

        s.spotlight(g, "text editor")
        g.until(lambda: "editor: new document" in g.log(), "Text Editor opens", 20)
        time.sleep(1)
        for text, label in (("Hello from the Mac, Größe 大きさ", "a short text"), (LONG, f"a long text ({len(LONG.encode())} bytes)")):
            to_guest(text)
            n = count("editor: pasted")
            g.key("ctrl-a")
            g.key("ctrl-v")
            expect(lambda: count("editor: pasted") > n, f"Text Editor pastes {label}")
            before = len(mac.received)
            g.key("ctrl-a")
            g.key("ctrl-c")
            expect(lambda: len(mac.received) > before, f"{label} copied in Text Editor reaches the Mac")
            assert mac.received[-1] == text, f"changed on the way: {mac.received[-1][:80]!r}"
        print("PASS both texts came back byte for byte", flush=True)

        # What the Mac was given does not come back as something new.
        arrivals, sent = count("clipboard from the Mac"), len(mac.received)
        time.sleep(4)
        assert count("clipboard from the Mac") == arrivals and len(mac.received) == sent, "the text went round in circles"
        print("PASS nothing goes round in circles", flush=True)

        # The Terminal: its window is at (70, 112); text starts below the bar.
        terminal = next((int(m[1]) for m in re.finditer(r'peel: window (\d+) "Terminal', g.log())), None)
        x, y, _, _, content_x, content_y = frame_of(g, terminal)[:6]
        g.click(x + 300, y + 12)
        time.sleep(.5)
        before = len(mac.received)
        drag(g, (content_x + 6, content_y + 6 + 7), (content_x + 600, content_y + 6 + 14 * 4 + 7))
        g.key("ctrl-shift-c")
        expect(lambda: len(mac.received) > before, "a selection in the Terminal reaches the Mac")
        assert "the Orange OS shell" in mac.received[-1] and "type 'help' for builtins" in mac.received[-1], repr(mac.received[-1])
        assert not re.search(r"[^\n] +$", mac.received[-1], re.M), "lines end without padding"
        print(f"PASS the Terminal's text: {mac.received[-1].splitlines()[1].strip()!r}", flush=True)
        to_guest("notify")
        n = count('desktop: notification "Hello from the terminal"')
        g.key("ctrl-shift-v")
        expect(lambda: count("squeeze: pasted 6 bytes") > 0, "the Mac's text is typed into the shell")
        g.key("ret")
        expect(lambda: count('desktop: notification "Hello from the terminal"') > n, "and runs as a command")

        if browser:
            import browser_smoke as b
            g.click(*b.DOCK_BROWSER)
            g.until(lambda: b.loads(g, "file:///share/browser/start.html") >= 1, "the browser starts", 120)
            time.sleep(1)
            to_guest("10.0.2.2:38459/page.html")
            g.click(*b.ADDRESS)
            g.key("ctrl-v")
            g.key("ret")
            g.until(lambda: "orange-browser: loaded https://10.0.2.2:38459/page.html" in g.log(), "an address copied on the Mac opens in the browser", 60)
            time.sleep(1)
            to_guest("words from the Mac")
            g.key("ctrl-v")
            g.until(lambda: 'title "typed:words from the Mac"' in g.log(), "a web page's field takes the Mac's text", 20)
            g.key("x")
            g.key("ctrl-a")
            before = len(mac.received)
            g.key("ctrl-c")
            expect(lambda: len(mac.received) > before, "text copied in a web page reaches the Mac")
            assert mac.received[-1] == "words from the Macx", repr(mac.received[-1])

        mac.allowed = False
        time.sleep(1.5)
        arrivals = count("clipboard from the Mac")
        mac.copy("not allowed")
        time.sleep(4)
        assert count("clipboard from the Mac") == arrivals, "text passed without permission"
        mac.allowed = True
        expect(lambda: count("clipboard from the Mac") > arrivals, "sharing starts again once allowed")
        for secret in ("Größe", "not allowed", token.decode()):
            assert secret not in g.log(), "clipboard text or the key was logged"
        print("PASS no clipboard text in the log", flush=True)
        g.screenshot("clipboard")
    finally:
        mac.stop = True
        g.close()
    print(f"Clipboard checks passed; evidence in {g.output}", flush=True)


def drag(g, start, end):
    g.move(*start)
    time.sleep(.2)
    g.monitor("mouse_button 1")
    for i in range(1, 11):
        g.move(start[0] + (end[0] - start[0]) * i // 10, start[1] + (end[1] - start[1]) * i // 10)
        time.sleep(.03)
    g.monitor("mouse_button 0")
    time.sleep(.2)


if __name__ == "__main__":
    main()
