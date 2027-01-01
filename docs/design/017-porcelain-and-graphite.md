# 017: Porcelain and Graphite, the look of every window

*1 January 2027.* The owner found the windows soft, plain and not Retina-sharp,
and asked for smooth curves and a professional, luxurious look across the whole
system. This is what was wrong, and the design that replaced it.

## Why it looked soft

1. **The picture was stretched.** Full screen on the owner's MacBook Air is
   1470 x 924 points, 2940 x 1848 pixels. Orange OS drew 2560 x 1600, so macOS
   enlarged it by 15% and then reduced it to the panel: two filters over every
   letter. `scripts/run-arm.sh` now asks the Mac for its size and passes
   `screen=2940x1848` to the kernel (`arch/aarch64/bootinfo.zig`), which makes
   the picture exactly that large. Nothing is scaled inside or outside the
   guest. `ORANGE_SCREEN=WxH` overrides it; tests keep 2560 x 1600.
2. **Letters sat on whole points.** Each advance was rounded, so words had
   uneven gaps ("TextEditor"). The pen now moves in 1/64 pixel with the font's
   own kerning, and letters are drawn without hinting (`libs/typography`).
3. **Circles had flat sides** and corners were quarter circles (see Curves).
4. **Lines were two pixels thick.** Separators and edges are now one.

## The design

Two neutral materials and one accent, the deep orange of the name.

| | Porcelain (Coastal, Citrus) | Graphite (Aurora) |
|---|---|---|
| Behind text | `#FDFDFE` | `#1C1D20` |
| Behind cards, sidebars | `#F2F2F5`, `#F0F0F3` | `#17181B`, `#18191C` |
| Card, raised key | `#FFFFFF` | `#232429`, `#34363D` |
| Text, quiet text | `#17181C`, `#5A5E67` | `#F3F3F5`, `#A6A9B1` |
| Accent as ink, as a fill | `#C4460A` | `#FF8A45`, `#C4460A` |

- `ui.Tone` (`libs/desktop-ui/ui.zig`) is the palette in use. Peel tells each
  window the theme when it opens (`DisplayInfo.theme`) and when it changes
  (`Op.appearance`), so the dark theme is dark **inside** every app as well.
  The browser uses it too, and tells web pages (`prefers-color-scheme`).
- Terminal and Calculator are dark in both (`WindowFlags.dark`), title bar
  included.
- **Raised and sunken.** What can be pressed or is chosen stands out (`raised`:
  a soft shadow, and light along the upper edge). What holds something is set
  in (`sunken`: a groove, a field, a slider's track).
- **Text has styles**, not sizes: body, strong, small, section, title, heading,
  large, hero (`ui.Text`).
- A unit test measures the contrast of every text colour on every background
  in both palettes: 7 to 1 for text, 4.5 to 1 for quiet text.

## Curves, edges, shadows

- `peel/curve.zig`: panel corners are superellipse quadrants, so the curve
  starts gently instead of at a kink. Pills and circles are true circles. Each
  pixel's coverage is counted from 64 points once and kept.
- `Surface.edge`: a line exactly one physical pixel wide, brighter at the top,
  as light falls on a real edge. Every window has a dark one and a lit one.
- `gfx.paintShadow`: a wide faint layer says how high a window floats and a
  tight one where it touches. A blurred rectangle is a product of two curves,
  so it costs one multiplication a pixel. A 4 x 4 dither hides the steps.

## Also

- Time zone: Orange OS follows the Mac. The launcher passes it at start and the
  companion repeats it once a minute (`kernel/time/zone.zig`, system call 167).
  `-Dtimezone-minutes` remains the fallback with no Mac to ask.
- On screens larger than 1280 x 800 the apps' opening places are centred.

## Limits

- The wallpaper originals are 1586 x 992, so the background itself is still
  enlarged. Any larger PNG can replace them in `assets/wallpapers/`.
- The PC version stays at 2560 x 1600 (`boot/limine.conf`).
- Moving the window to a screen of another size while running scales the
  picture again until the next start.
