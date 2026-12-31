# 016: What Parallels Desktop does, and what Orange OS takes from it

Written 31 Dec 2026. The question from the owner: Orange OS is tiny, yet
YouTube was a struggle. Parallels runs all of Windows, Chrome and games in
a window on the same Mac. How, and can we do the same?

## 1. The short answer

1. Size is not what makes a guest fast. Where its instructions run is.
   Parallels on Apple silicon runs the Arm build of Windows directly on the
   Mac's processor. Orange OS was an x86 system there, translated one
   instruction at a time. Since stage A5 (015) Orange OS and its browser run
   directly on the processor too.
2. Parallels does not pretend to be a real graphics card. It hands the
   guest's drawing calls to the Mac's own graphics system, Metal.
3. The rest is years of work on the joins between the two systems: windows,
   clipboard, files, display size.

Orange OS now has the first. It has a simple form of the second (a 2D
virtual GPU, no 3D). It has part of the third (the companion, x86 only so
far).

## 2. What is known, and how well

Parallels is closed and publishes little about its insides. "Vendor" marks
what only Parallels says about itself.

| Area | What Parallels does | Source |
|---|---|---|
| Processor | Can use Apple's hypervisor or its own, and recommends Apple's (written for macOS 11) | vendor [1] |
| Processor speed | Three other setups on Apple's hypervisor were within about 6 percent of each other; Parallels itself was not measured | [2] |
| PC (x86) systems | Also translated in Parallels, and Parallels itself calls that "really slow": 2 to 7 minutes to start Windows | vendor, reported in [3] |
| 3D graphics | DirectX 11.1 and OpenGL 4.3, translated to Metal. No DirectX 12, no direct use of the graphics chip | vendor [4], [5] |
| Games | Those within DirectX 11 run; some large ones do not | vendor [4] |
| Video | A user in its forum reports that Windows does not get the Mac's video decoder: the processor decodes. A reviewer saw 4K HDR play smoothly on an M4 with four processors given to Windows | user [6], review [7] |
| Video, when it goes wrong | A user reports heavy lag and crackling sound on YouTube in 2026 | user [8] |
| Integration | Windows apps in Mac windows (Coherence), clipboard, shared folders, drag and drop, matching the display's size | vendor [9] |
| Cost of integration | A user reports Coherence keeping the graphics chip at 65 to 80 percent, against 2 percent in a window | user [10] |

Not documented anywhere we found: how its Metal translation is built, its
disk, network and sound devices, or independent speed measurements.

## 3. What this means for 1080p YouTube

Target (owner): at least 1080p, smooth.

- Direct access to the Mac's video decoder is not required. If the forum
  report is right, Parallels does without it. Our decoder runs natively:
  1,364 frames a second for VP9 and 1,607 for H.264 on 320x240 test clips.
  A 1080p frame has 27 times the pixels, so this suggests roughly 50 to 60 a
  second on one stream of work; it has to be measured, and decoding on
  several processors helps.
- The likely limit is what happens after decoding. Without a GPU path,
  WebKit converts and copies each picture several times on the processor
  (its own developers describe this cost at HD sizes [11]), then Peel copies
  it, then QEMU copies it into a Mac window [12].
- So: measure each step first, then remove copies.

## 4. Can we have games?

Possible, and large. The path others have proven on a Mac is: a guest
Vulkan driver (Mesa's Venus) sends commands through virtio-gpu to a host
program that runs them on Metal.

- It works today outside QEMU: The steamac project runs Arm SteamOS this way on macOS
  15 and later [13]. UTM 5 has an experimental DirectX 12 form [14].
- In QEMU it is still patches under review, not a release [15], [16].
- The newer Metal layer, KosmicKrisp, needs macOS 26 [17]; this Mac runs
  15.7, where the older MoltenVK is the choice.
- On our side it needs virtio-gpu 3D contexts and shared memory in the
  kernel, and Mesa ported to Orange OS. Every source assumes Linux there.

It should follow smooth video, not come before it.

## 5. What we take, in order

| # | Idea | Orange OS today | Next |
|---|---|---|---|
| 1 | Run on the real processor | Done on Arm (015, A0 to A5) | Keep x86 for PCs |
| 2 | Smooth video without special hardware | Browser limited to 480p, set for the emulated PC | A6: measure 1080p, raise the limit, remove copies, decode on several processors |
| 3 | Interrupts instead of polling | Disk, network and input are polled | A6 and A7, as measurements call for it |
| 4 | One app to open it all | The Mac launcher starts the x86 system | A7: it starts the Arm one |
| 5 | Real battery, Wi-Fi, volume | Companion works with the x86 system only | A7 |
| 6 | Shared clipboard | Not built | 014, M10 |
| 7 | Shared folder with the Mac | Not built | After M10 (014, section 2) |
| 8 | The screen follows the window's size | Fixed at 2560x1600 | After A7: virtio-gpu reports size changes |
| 9 | Guest windows among Mac windows | Not built | Later. Watch the cost [10] |
| 10 | 3D through Metal | 2D only | A programme of its own, section 4 |

## 6. Sources

1. https://www.parallels.com/blogs/system-extensions-big-sur/
2. https://computingforgeeks.com/parallels-vs-utm-vs-vmware-fusion/
3. https://tech.slashdot.org/story/25/01/15/0216248/
4. https://kb.parallels.com/en/129497
5. https://www.parallels.com/blogs/cad-gpu-performance-mac-vm/
6. https://forum.parallels.com/threads/h265-hardware-accelerated-video-decoding-on-windows.367344 (search summary only)
7. https://www.techradar.com/pro/parallels-desktop-19-review (search summary only)
8. https://forum.parallels.com/threads/youtube-creates-huge-lag-vm-windows-11-arm.369314 (search summary only)
9. https://www.parallels.com/blogs/utm-alternatives-to-mac/
10. https://forum.parallels.com/threads/hi-cpu-usage-for-windows-11-in-coherence-on-mac-m1.368398/latest (search summary only)
11. https://blogs.igalia.com/vjaquez/composited-video-support-in-webkitgtk/ (search summary only)
12. https://patchew.org/QEMU/20241223221645.29911-1-phil@philjordan.eu/ (search summary only)
13. https://github.com/fxgl/steamac
14. https://www.ithinkdiff.com/utm-5-mac-directx-11-12-windows-vulkan-snapshots/ (search summary only)
15. https://patchew.org/QEMU/20251203040754.94487-1-j@getutm.app
16. https://patchew.org/QEMU/20260317174915.31829-1-lucaaamaral@gmail.com
17. https://khronos.org/blog/from-portability-to-conformance-a-new-chapter-for-layered-vulkan-on-apple

Three MacRumors threads could not be read (the site refuses automated
readers). The Hacker News comments we found hold opinions and no
measurements.
