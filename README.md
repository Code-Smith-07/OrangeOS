<div align="center">

# Orange OS

**A modern operating system, written from scratch.**

*An independent kernel, filesystem, and desktop. No Linux or BSD base.*

[![License: MIT OR Apache-2.0](https://img.shields.io/badge/license-MIT%20OR%20Apache--2.0-orange.svg)](LICENSE)
[![Architecture](https://img.shields.io/badge/arch-x86__64-orange.svg)](ARCHITECTURE.md)
[![Language](https://img.shields.io/badge/language-Zig-orange.svg)](https://ziglang.org)
[![Status](https://img.shields.io/badge/status-Phase%209-orange.svg)](ARCHITECTURE.md#16-development-roadmap)

**[Read the Architecture](ARCHITECTURE.md)**

![Orange OS Coastal Glass theme](docs/screenshots/theme-coastal.png)

</div>

---

## What this is

Orange OS is a from-scratch operating system for `x86_64` — its own kernel, its
own C library, its own filesystem, its own display server, its own desktop.
It is not a Linux distribution and shares no code with any existing OS.

Three things define the project:

**Written from scratch.** The kernel and core userland are original project
code. The desktop uses openly licensed Inter and JetBrains Mono typefaces; their sources,
license, and reproducible coverage-atlas generator are included in the repo.

**Room for a rich desktop.** The baseline is **3 GiB RAM and 2 CPU cores**,
with GPU acceleration and larger profiles allowed when justified. Memory,
CPU use, and latency remain measured; the old 128 MiB / 1% limits no longer
block UI improvements. See the [resource policy](ARCHITECTURE.md#162-resource-policy-revised-september-6-2026).

**Beautiful by design.** Compositing, animation, and typography are Phase 0
concerns, not something bolted on later.

---

## Architecture at a glance

```
  APPLICATIONS      Squeeze · Files · Settings · Editor · Monitor
  TOOLKIT           Segment       widgets, layout, text, theming
  DESKTOP           Grove         panel, dock, launcher
  DISPLAY SERVER    Peel          compositor, window mgmt, input
  SERVICES          Seed (init) · devmgr · netd · audiod · logd
  C LIBRARY         Pulp / musl   Zig runtime; musl 1.2.5 + libc++ for C/C++
  ══════════════════════════════════════════════════ ring 3 / ring 0
  KERNEL            Zest          sched · mm · vfs · ipc · drivers
  ARCH LAYER        x86_64        GDT · IDT · paging · APIC
  BOOT              Limine        UEFI / BIOS
```

Every component has a citrus name. Full detail — including the complete file
tree, memory layout, syscall ABI, and IPC model — is in
**[ARCHITECTURE.md](ARCHITECTURE.md)**.

| Name | Component |
|------|-----------|
| **Zest** | The kernel |
| **Pulp** | C standard library |
| **Seed** | init, PID 1 |
| **Peel** | Display server / compositor |
| **Segment** | Widget toolkit |
| **Grove** | Desktop shell |
| **Squeeze** | Terminal emulator |
| **Juice** | Command-line shell |
| **Crate** | Package manager |
| **CitrusFS** | Native filesystem |
| **Marmalade** | Debug and trace subsystem |

---

## Status

**Orange OS themes.** The Appearance panel now offers Coastal Glass, Citrus
Atelier, and Midnight Aurora. Each selection changes the cached image-backed
wallpaper, menu bar, dock, floating panels, accents, and window chrome. The
dark variant uses light shell text for contrast. Theme choice is session-only
because persistent user preferences are not yet implemented. Application
content is not yet theme-aware; a light app can remain open under the dark
shell. These native screenshots show all three themes:
[Coastal Glass](docs/screenshots/theme-coastal.png),
[Citrus Atelier](docs/screenshots/theme-citrus.png), and
[Midnight Aurora](docs/screenshots/theme-aurora.png).

**Daybreak desktop.** A colourful desktop with three selectable themes,
smooth Inter typography, a frosted-glass app dock, a top menu/status bar, and
rounded windows with soft shadows. The controls work: close, minimize and
restore, zoom, switch apps, reveal the desktop, and choose a wallpaper.
Welcome, Terminal, Clock, and About share the new visual language.
The dock now includes **Files and Trash**, with richer shared icons and a
redesigned Welcome hub. Every window follows one design in a light and a true dark version,
[Porcelain and Graphite](docs/design/017-porcelain-and-graphite.md): smooth
corners, one-pixel lit edges, soft shadows, and even letter spacing. Files now opens in a
[native folder grid](docs/screenshots/refined-files.png) with a working
list/grid switcher; it browses real guest folders and previews text;
Trash inspects `/Trash`. Both are currently read-only—move, restore, and
permanent deletion are not yet supported.
Files also has real **folder-local search** (click Search or press Ctrl+F),
arrow/Home/End selection and Enter to open. Escape clears search; Backspace
edits it while focused. Directory enumeration now continues beyond the former
32-entry syscall limit (the UI explicitly caps each folder at 256 entries).
ASCII text previews read up to 64 KiB and support Page Up/Down or footer arrows,
with a visible truncation notice. This is not recursive content search or editing.
The desktop draws at **2x, at the exact size of the Mac's own screen** on Apple
Silicon (2940×1848 on a 13-inch MacBook Air) and at 2560×1600 on the PC build,
so nothing is stretched. The top-right corner shows the **real weekday, date,
and live time** in the Mac's own time zone; without a Mac to ask it uses the
zone it was built with (`-Dtimezone-minutes=330`, India, by default).
Click the date for a frosted calendar with month navigation, a Today shortcut,
and a working Open Clock button. Welcome adds glass-framed artwork and quick
Windows, Trash, and About shortcuts; blank clicks no longer repaint the hub.
Calendar redraws use retained layers and precise damage. The eight-window QEMU
regression, with a live Clock behind the glass, measured **41 ms p95 / 45 ms max**
for warm frames and **43 ms max** for month navigation; cold opening was 109 ms.
These are compositor-work measurements, not a claim of 60 fps presentation.

This is the first complete desktop-shell pass, not macOS feature parity.
See [Daybreak's controls and current limits](docs/design/007-daybreak.md).
The next programme is tracked in the
[Aurora production desktop plan](docs/design/010-production-desktop-plan.md),
with separate acceptance gates for UI, a native browser, services and real
hardware controls. These phases are planned, not completed features.
The [feature reality audit](docs/design/010-production-desktop-plan.md#feature-reality-audit--2026-09-23)
separates working, partial and missing features, with the backend and acceptance
checks required to make each remaining feature real.

**MacBook host bridge.** The [Mac companion](host/macos/README.md) now
exchanges authenticated capabilities, live Mac time/timezone and heartbeats with
the actual QEMU guest, including reconnect testing. Click the menu-bar controls
icon for **Control Center**: real Mac Wi-Fi/Bluetooth state, output volume,
battery/AC state and display-adapter availability. Compact menu-bar indicators
show these live observations; disconnected/unknown readings are marked `?`.
Control Center is a top-right, rounded glass panel, not a draggable app window:
no title bar or traffic lights, grouped status tiles, and pill-shaped sliders.
It follows all three desktop palettes. Escape, an outside click, or another click
on the menu icon dismisses it; reopening reuses the same client. It is excluded
from the dock and window overview, and an outside dismissal never clicks through.
A native volume slider sends
requests to CoreAudio after you enable sound control in the companion's Mac
menu; revoke that grant there at any time. The guest reports pending, denied,
unsupported, changed-route and disconnected outcomes. Unchanged snapshots do
not repaint. A separately granted brightness slider now controls the built-in
Mac display (5–100%) through a capability-probed DisplayServices compatibility
adapter. Actual same-level write/readback passed on this Mac; this private API
may change with macOS updates. Interactive physical-slider acceptance is still
manual. Radio changes and Bluetooth pairing remain unfinished.
See the [native Control Center screenshot](docs/screenshots/control-center.png).

**Browser (updated 2026-09-28).** The browser engine is **WPE WebKit**, WebKit's
embedded port, built from source as a Linux/musl target and linked statically
for OrangeOS; the kernel ABI is its own, and a userland layer translates musl's
Linux calls. **WPE WebKit already renders web pages inside OrangeOS on the CPU**
([first render](docs/screenshots/wpe-first-render.png)): its UI, web and network
processes run in the guest, pages load, JavaScript runs, and HTTPS works through
libsoup and OpenSSL with Mozilla's roots. **Orange Browser** opens from the
dock's Browser icon on a browser image: an address field, Back, Forward and
Reload, keyboard, mouse and wheel, and real sites over QEMU's network
([Wikipedia in Orange Browser](docs/screenshots/orange-browser-wikipedia.png)).
Tabs, JavaScriptCore's JIT (with W^X kept: code is written through a second
mapping) and a profile that survives a reboot (cookies and site data on the
`/data` disk, [013](docs/design/013-data-volume.md)) work too. Video and
sound play through GStreamer and FFmpeg (H.264, VP9, AAC, Opus; Media Source
Extensions, so YouTube plays, if choppily under emulation), with sound
through a new `/dev/audio` and, in the preview, the Mac's speakers. Not yet:
WebGL, DRM video, AV1. The plan, milestones and every
recorded WebKit patch are in [012](docs/design/012-wpe-webkit-browser.md). The
earlier Chromium plan was dropped on 2026-09-28 after WPE passed its gate; its
document stays as the [runtime history](docs/design/011-native-chromium-browser.md).

The runtime underneath, each part tested in QEMU on two and four vCPUs:

- **Memory:** sparse reserve/commit across a 16 TiB arena, with up to 16,384
  mappings per program. W^X executable memory for a JIT. Changes are safe while
  other CPUs run the same program: remote TLB shootdowns, and waits for
  in-flight kernel copies before memory is freed.
- **Processes and threads:** process records shared by threads; up to 512
  threads per program and 1,024 system-wide; private TLS and futex waits.
  Exit or a fault in any thread ends the whole program, and every resource is
  reclaimed.
- **C and C++:** musl 1.2.5 (stdio, malloc, pthreads, TLS, files) and LLVM
  libc++/libc++abi/libunwind (exceptions, RTTI, iostreams, `std::format`,
  `std::thread`). A userland layer translates musl's Linux calls into OrangeOS
  calls.
- **Files:** a writable in-memory `/tmp` (create, write, truncate, rename,
  unlink while open, directory listing, `pread`/`pwrite`). The disk itself
  stays read-only.
- **Network:** BSD sockets through musl: TCP and UDP descriptors, blocking and
  non-blocking with poll/epoll, `getaddrinfo` and DNS through
  `/etc/resolv.conf`. TCP has 64 KiB windows with several segments in flight,
  retransmission, resets and keepalive. A kernel network thread handles
  receive and timers. Not yet: listening sockets, loopback, IPv6.
- **Reliability:** the long-standing intermittent kernel panic was found and
  fixed. Scheduler, heap and spawn checks catch that class of bug early.
- **Files, locks and TLS:** POSIX and open-file-description record locks
  (SQLite), the Mozilla trust store at `/etc/ssl/cert.pem`.

`ORANGE_VM_PROFILE=browser` selects a 4096 MiB, two-vCPU guest across the
preview, test and run launchers (the desktop default stays 3072 MiB).

**Input responsiveness.** Relative pointer travel is independent of Retina
scaling, sleeping input consumers wake promptly, and unchanged menu/dock glass
and shadows are cached. Rapid-input checks now include queue-to-publication
delay. Large-window dragging remains slow under x86 emulation on Apple Silicon;
see the [measured results and remaining work](docs/design/009-desktop-performance.md).
The Windows overview now uses a captured backdrop with live cached previews;
hovering cards no longer rebuilds the entire frosted workspace. Eight-window
checks cover switching, minimized previews, and closing/reopening apps.
Window bodies now share a clean antialiased lower edge with their app content:
no pale corner wedges, mismatched clipping, or bright bottom seams.

**Phase 9e complete.** Orange OS now idles a full two-core desktop at
**0.33% CPU** with the high-DPI frosted desktop and live clock in the latest resource-budget run. This is an idle measurement, not an interaction frame-rate claim. Scheduler sleeps, IPC,
console and PTY reads, and the Peel compositor all block until real work
arrives; a static desktop no longer keeps every core runnable. UEFI/NVMe boot,
panic replay, and the complete size, memory, latency, and idle-CPU budget
remain checked end to end.

| Phase | Milestone | Status |
|-------|-----------|--------|
| 0 | Boot, serial, framebuffer | **Done** |
| 1 | GDT, IDT, exception handling | **Done** |
| 2 | Memory management | **Done** |
| 3 | Interrupts and time | **Done** |
| 4 | Processes and scheduling | **Done** |
| 5 | Storage and filesystems | **Done** |
| 6 | Userland, IPC, and Seed | **Done** |
| 7a | PS/2 input, framebuffer handoff, and the Peel compositor | **Done** |
| 7b | Peel display protocol | **Done** |
| 7c | Pseudo-terminals and the Squeeze terminal emulator | **Done** |
| 7d | Segment widget toolkit and the Grove launcher | **Done** |
| 8a | SMP: every processor boots | **Done** |
| 8b | Cross-CPU scheduling | **Done** |
| 8c | Networking: e1000, ARP, IPv4, and ICMP | **Done** |
| 8d | UDP sockets, DHCP, and DNS | **Done** |
| 8e | TCP: fetching a page over a real handshake | **Done** |
| 8f | Intel HD Audio | **Done** |
| 8g-a | xHCI controller bring-up and device enumeration | **Done** |
| 8g-b | USB control transfers and device enumeration | **Done** |
| 8g-c | USB HID input | **Done** |
| 9a | UEFI boot from a single USB image | **Done** |
| 9b | NVMe storage | **Done** |
| 9c | Panic replay after compositor takeover | **Done** |
| 9d | Enforced resource-budget harness | **Done** |
| 9e | Blocking waits and <1% desktop idle CPU | **Done** |
| 9f | Booting physical hardware | Next |

See the [full roadmap](ARCHITECTURE.md#16-development-roadmap) for what each
phase contains and honest time estimates.

### Measured resource budget

Measured by `./scripts/budget.sh` on QEMU q35 with 3 GiB, two processors,
UEFI, and an NVMe root disk (Daybreak desktop, September 6, 2026):

| Metric | Limit | Measured | Result |
|--------|------:|---------:|--------|
| Kernel image | < 2 MB (goal) | **0.81 MB** | Pass, advisory |
| `.bss` | < 512 KB (goal) | **171 KB** | Pass, advisory |
| Full desktop idle memory | ≤ 3 GiB | **85.77 MB** | Pass |
| Full desktop idle CPU | < 1% (goal) | **0.33%** | Pass, advisory |
| Context switch | < 500 ns | **22 ns** | Pass † |
| Syscall round-trip | < 200 ns | **164 ns** | Pass † |
| Boot to scheduler | < 2 s | **2.245 s** | Over † |

† Development runs QEMU's TCG x86_64 emulation on Apple Silicon. Timing is
reported rather than failed until it can be measured on native hardware; the
RAM ceiling is the resource gate; other thresholds are advisory. Launchers
and this measurement use the new 3 GiB / 2-vCPU baseline.

---

## Building

**Requirements** (macOS):

```bash
brew install qemu xorriso zig@0.14 && brew link --overwrite zig@0.14
```

> **Zig 0.14.1 is required — not 0.16.** Zig 0.16's bundled LLD segfaults when
> linking any freestanding x86_64 binary, and its self-hosted ELF linker
> silently ignores linker scripts, which places the kernel at `0x1000000`
> instead of the higher-half address `-mcmodel=kernel` requires. 0.14.1 handles
> both correctly.

Then fetch the bootloader, create a disk, and build:

```bash
./scripts/fetch-limine.sh && ./scripts/mkdisk.sh && zig build run
```

| Command | What it does |
|---------|--------------|
| `zig build` | Compile and assemble `build/orange.iso` |
| `./scripts/run-desktop.sh` | Run the built desktop; full screen with one guest cursor on macOS |
| `zig build -Ddesktop-profile -Dwpe-probes && ORANGE_WPE_PROBES=1 ./scripts/mkdisk.sh` | Build the desktop image with Orange Browser (needs the WPE build in `build/wpe`, see [012](docs/design/012-wpe-webkit-browser.md)) |
| `./scripts/run-browser-profile.sh` | Full-screen desktop with the 4 GiB browser profile; with the image above, Orange Browser is in the dock |
| `python3 tools/mkdata.py build/data.img` | Create an empty data disk for `/data` (mkdisk makes one if missing and never overwrites it) |
| `python3 tools/data_volume_smoke.py` | Check that `/data` survives reboots and a damaged save |
| `python3 tools/browser_smoke.py` | Headless browser checks: dock launch, links, Back, HTTPS address, typing, wheel |
| `ORANGE_DISK_PROFILE=browser ./scripts/mkdisk.sh` | Build a separate sparse 2 GiB guest filesystem for future browser installation; no browser executable yet |
| `python3 tools/browser_disk_smoke.py` | Verify and boot the browser-capacity disk in QEMU |
| `ORANGE_VM_PROFILE=browser zig build run` | Boot the 4 GiB profile through the normal build target |
| `python3 tools/desktop_smoke.py` | Headless QEMU desktop interaction checks and screenshots |
| `zig build run` | Boot in QEMU with serial on stdio |
| `zig build debug` | Boot halted, GDB stub on `:1234` |
| `zig build trace` | Boot with interrupt and fault tracing |
| `zig build -Dtick-hz=100` | Lower the scheduler tick rate |
| `zig build -Dblk-test run` | Run block device read/write tests |
| `zig build -Dfs-test run` | Run filesystem tests |

For the new desktop, run `zig build && ./scripts/mkdisk.sh`, then
`./scripts/run-desktop.sh`. On a Mac it also starts the **OrangeOS
Companion**, so the menu bar and Control Center show the Mac's real Wi-Fi,
battery, brightness and sound (Bluetooth after you allow it once from the
companion's menu-bar item); `ORANGE_BRIDGE=0` runs without it, and the
indicators then show "?". Click an app in the dock to launch, focus, or
restore it. The Orange OS menu also opens a **new** terminal. **Option+Space**
(or the magnifier in the menu bar) opens **Spotlight**: type to find an app, an
open window, a setting or a theme, or to work out a sum, then Return.
**Option+Tab** shows the app switcher; keep Option held, Tab to move, release
to switch. **F3** shows all windows, **F4** opens Appearance, **F11**
reveals/restores the desktop, and **Escape** dismisses a panel. Windows
**resize** from any edge or corner, a **double click** on the title (or on
Files' and the browser's own toolbar) zooms and restores, and dragging a
window to the **left or right screen edge** tiles it to that half. Open and
minimise are animated; Appearance has a **Reduce motion** switch. The chosen
theme and Reduce motion are kept on the `/data` disk across restarts.

The menu bar shows the front app's own menus (File, Edit, View...) and a
**Window** menu, a **bell** with recent notifications, and the Orange menu
(About, Settings, Lock Screen). The apps: **Files** (Documents on the data
disk, New Folder, Rename with F2, Trash with Put Back, Quick Look on Space,
double click to open), **Text Editor** (safe saving, asks before closing
unsaved work), **Image Viewer** (PNG, BMP, PPM), **Calculator**, and
**Settings**. In Settings, Wi-Fi, Bluetooth, Sound and Display change the
Mac's real hardware through the companion, and **Lock Screen** sets a
password: OrangeOS then starts at a lock screen and locks after the idle
time you choose. Spotlight also finds files in Documents. On a Mac, function keys
may require `Fn`; Command shortcuts stay with the Mac, so OrangeOS uses Option.
The plan to bring the whole system to a macOS level of finish, with sizes
measured from macOS itself and the path to UTM, VirtualBox and VMware, is
[014](docs/design/014-macos-class-experience.md).

**Arm64 (the desktop runs natively).** On an Apple Silicon Mac the x86
system above is emulated instruction by instruction, which is why heavy
pages and video are slow there. The fix is an Arm64 build that Apple's
Hypervisor runs directly, the way Parallels runs Windows, with paravirtual
(virtio) disk, network, keyboard, mouse and GPU. The kernel is one source
for both processors (`kernel/arch/arch.zig` is the wall between them), and
the Arm system boots to the same desktop with every app:

```sh
zig build arm               # kernel and 65 programs for Arm64
scripts/mkdisk-arm.sh       # build/arm64-disk.img and the data disk
scripts/run-arm.sh          # the desktop, native on an Arm host
python3 tools/arm_smoke.py  # kernel, programs, devices, natively and emulated
```

The PC's desktop suites run on it unchanged (`ORANGE_ARCH=arm64 python3
tools/desktop_smoke.py`, after `zig build arm -Ddesktop-profile`). Sound,
the Mac's real hardware and Orange Browser (`-Dwpe-probes`, see 015) work
there too, with 1080p video at 60 frames a second. On an Apple Silicon Mac
`scripts/run-desktop.sh` starts this system. The plan, the numbers and the
limits are in
[015](docs/design/015-arm64-native.md); what we take from Parallels Desktop is
in [016](docs/design/016-lessons-from-parallels.md); the look of the windows is
in [017](docs/design/017-porcelain-and-graphite.md).

Userland defaults to `ReleaseSafe` when the kernel is built in Debug mode,
so software graphics remain responsive while retaining bounds checks. Use
`zig build -Duser-optimize=Debug` to debug userland instruction by instruction.
Inter's atlas is checked in; ordinary builds do not require Python imaging
libraries or network access.

Add `-smp 4` to the QEMU command line to boot with four processors,
`-netdev user,id=n0 -device e1000,netdev=n0` for networking, and
`-audiodev wav,id=snd0,path=out.wav -device intel-hda -device hda-output,audiodev=snd0`
to record what the machine plays. Add
`-device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0` for USB.

> **A note on timer accuracy under emulation.** The scheduler tick is
> best-effort; timekeeping is not. QEMU's TCG emulation on a non-x86 host
> cannot service 1000 interrupts a second and drops roughly a third of them,
> which the kernel detects and reports at boot. Uptime and all timeouts derive
> from the TSC, so they stay correct regardless — only scheduling granularity
> is affected. Use `-Dtick-hz=100` for a clean tick rate under emulation.

**Debugging:**

```bash
gdb build/kernel.elf -ex 'target remote :1234' -ex 'break kmain'
```

Run the memory subsystem stress tests:

```bash
zig build -Dmm-test run
```

Exercise the fault path, then resolve the backtrace to function names:

```bash
zig build -Dfault-test run
```

```bash
./tools/symbolize/symbolize.py < build/serial.log
```

A page fault reports the faulting address, a decoded cause, every register, and
a frame-pointer backtrace:

![Orange OS fault diagnostic](docs/screenshots/phase1-fault.png)

---

## Design principles

1. **Correctness before performance** — a slow kernel that works can be optimized
2. **Explicit before clever** — kernel code is read at 3 AM chasing a triple fault
3. **No silent failure** — every fallible operation returns an error
4. **One allocator per purpose** — never mix allocation domains
5. **Architecture behind a wall** — porting must touch exactly one directory
6. **The desktop is not privileged** — if the compositor dies, the system lives
7. **Measure every byte** — memory footprint is a tracked CI budget

---

## License

Dual-licensed under either:

- **[Apache License 2.0](LICENSE-APACHE)** — includes an explicit patent grant
- **[MIT License](LICENSE-MIT)** — short and permissive

at your option. `SPDX-License-Identifier: MIT OR Apache-2.0`

C programs link musl 1.2.5 (MIT), compiled from the copy bundled with Zig;
its copyright notice is installed at `/share/licenses/musl-COPYRIGHT.txt`.
C++ programs link LLVM's libc++, libc++abi and libunwind (Apache-2.0 WITH
LLVM-exception), from the same toolchain; their licenses are installed in
`/share/licenses`.

---

<div align="center">

### Official Vishwateja

**Developed by Vishwateja S B**
*Software Developer and AI Data Analyst*

© 2026 Official Vishwateja. All Rights Reserved.

---


*Written from scratch. Every layer. On purpose.*

</div>
