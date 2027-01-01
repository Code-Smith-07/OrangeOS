# OrangeOS icons: the brief the artwork was made from

Make every file below and save it under this folder with exactly the given name.

- `apps/`: 12 app icons, PNG, 1024 x 1024, opaque, full square.
- `objects/`: 6 objects, PNG, 1024 x 1024, transparent background.
- `symbols/`: 33 small symbols, SVG (not PNG).

All pictures must look like one family: same camera, same light from the top left, same level of realism. Make `apps/files.png` and `apps/terminal.png` first and check they look right together, then match the rest to them. Do not change any other file in this project.

## Full list: every file and its exact specification

### A. App icons: 12 files

The same for all 12: **PNG**, **1024 x 1024 px**, **perfect square with sharp 90 degree corners** (do not round them, the system cuts them to a 22 percent radius), **opaque with no transparency (RGB, no alpha)**, **no separate background: the material itself fills the whole square to every edge**, sRGB, important details inside the middle 820 x 820 px.

| No. | File name | Used for | Format | Size | Shape | Background | Shown at |
|---|---|---|---|---|---|---|---|
| 1 | `apps/welcome.png` | Welcome | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 2 | `apps/files.png` | Files | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 3 | `apps/terminal.png` | Terminal | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 4 | `apps/clock.png` | Clock | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 5 | `apps/about.png` | About | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 6 | `apps/browser.png` | Orange Browser | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 7 | `apps/editor.png` | Text Editor | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 8 | `apps/viewer.png` | Image Viewer | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 9 | `apps/calculator.png` | Calculator | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 10 | `apps/settings.png` | Settings | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 11 | `apps/activity.png` | Activity Monitor | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |
| 12 | `apps/windows.png` | Mission Control | PNG | 1024 x 1024 | Full square, sharp corners | None: material fills it, opaque | Dock 88 px, app switcher 192 px |

### B. Objects: 6 files

The same for all 6: **PNG with alpha (RGBA)**, canvas **1024 x 1024 px**, **transparent background**, only the object itself, centred, no square tile behind it, no floor, no shadow outside the object, clean edges without a white or dark rim.

| No. | File name | Format | Canvas | Object shape | Object size on the canvas | Background | Shown at |
|---|---|---|---|---|---|---|---|
| 13 | `objects/trash_empty.png` | PNG | 1024 x 1024 | Upright basket, taller than wide | about 760 x 900 | Transparent | Dock, 88 px |
| 14 | `objects/trash_full.png` | PNG | 1024 x 1024 | Same basket, paper above the rim | about 760 x 960, basket exactly as in trash_empty | Transparent | Dock, 88 px |
| 15 | `objects/folder.png` | PNG | 1024 x 1024 | Wide folder with a tab | about 920 x 740 | Transparent | Files, 96 px |
| 16 | `objects/document.png` | PNG | 1024 x 1024 | Portrait sheet, one folded corner | about 700 x 900 | Transparent | Files, 48 to 96 px |
| 17 | `objects/picture_file.png` | PNG | 1024 x 1024 | Portrait photo, one folded corner | about 700 x 900 | Transparent | Files, 48 to 96 px |
| 18 | `objects/brand.png` | PNG | 1024 x 1024 | Round fruit with a leaf | about 840 x 900 | Transparent | Menu bar 40 px, start-up 300 px |

### C. Small symbols: 33 files

The same for all 33: **SVG, not PNG**, **24 x 24 canvas** (`viewBox="0 0 24 24"`), symbol inside the middle **20 x 20**, **solid filled shape**, one colour **#000000**, **transparent background**, no square or circle behind it unless the table says so.

| No. | File name | Shape | Format | Canvas | Background | Shown at |
|---|---|---|---|---|---|---|
| 19 | `symbols/chevron_left.svg` | Back arrow head | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 20 | `symbols/chevron_right.svg` | Forward arrow head | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 21 | `symbols/chevron_up.svg` | Up arrow head | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 22 | `symbols/close.svg` | A cross | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 23 | `symbols/plus.svg` | A plus | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 24 | `symbols/minus.svg` | A minus | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 25 | `symbols/maximize.svg` | Two corner arrows pointing outwards | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 26 | `symbols/search.svg` | A magnifying glass | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 27 | `symbols/wifi.svg` | Wi-Fi waves | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 28 | `symbols/bluetooth.svg` | The Bluetooth sign | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 29 | `symbols/speaker.svg` | A loudspeaker with two sound waves | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 30 | `symbols/sun.svg` | A sun, for brightness | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 31 | `symbols/battery.svg` | An empty battery, lying down, the inside open so the level can be drawn in it | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 32 | `symbols/battery_charging.svg` | The same battery with a bolt | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 33 | `symbols/bell.svg` | A bell | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 34 | `symbols/controls.svg` | Two slide switches, one on and one off | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 35 | `symbols/lock.svg` | A closed padlock | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 36 | `symbols/user.svg` | A person, head and shoulders | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 37 | `symbols/display.svg` | A desktop screen on a stand | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 38 | `symbols/keyboard.svg` | A keyboard | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 39 | `symbols/clock.svg` | A clock | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 40 | `symbols/info.svg` | A round badge with an i | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 41 | `symbols/eye.svg` | An eye | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 42 | `symbols/pencil.svg` | A pencil | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 43 | `symbols/folder_plus.svg` | A folder with a plus | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 44 | `symbols/restore.svg` | An arrow turning back | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 45 | `symbols/save.svg` | An arrow into a tray | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 46 | `symbols/image.svg` | A picture with hills and a sun | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 47 | `symbols/document.svg` | A sheet with a folded corner | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 48 | `symbols/home.svg` | A house | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 49 | `symbols/apps.svg` | Four rounded squares | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 50 | `symbols/system.svg` | A gear | SVG | 24 x 24 | Transparent | 20 to 48 px |
| 51 | `symbols/trash.svg` | A waste bin | SVG | 24 x 24 | Transparent | 20 to 48 px |

Total: 51 files.

## Prompts

The text to generate each picture from. The list above wins where the two differ.

## 1. App icons (`apps/`)

### `apps/welcome.png`

A premium app icon for the Welcome app, 1024x1024, opaque PNG. A single fresh orange with real dimpled peel and one green leaf, resting in a shallow round recess of warm white glazed ceramic that fills the whole square. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/files.png`

A premium app icon for the Files app, 1024x1024, opaque PNG. The front of a deep blue fabric-bound archive box that fills the whole square, fine woven linen texture, a brushed steel label holder with a blank card in it, and the edges of a few cream paper sheets showing at the top. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/terminal.png`

A premium app icon for the Terminal app, 1024x1024, opaque PNG. A matte black machined metal panel that fills the whole square, with a large recessed dark glass screen in it. On the glass glows one simple prompt arrow mark and a short cursor bar, in warm orange light. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/clock.png`

A premium app icon for the Clock app, 1024x1024, opaque PNG. A fine wall clock face seen straight on, warm white enamel dial, thin polished steel rim, slim black hour ticks without any numerals, black hands at ten past ten and one thin orange second hand. The dial sits in a dark graphite leather surface that fills the whole square. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/about.png`

A premium app icon for the About This System app, 1024x1024, opaque PNG. A polished brushed aluminium plate that fills the whole square, with a small round orange enamel badge inlaid in its centre, and four tiny flush screws near the corners. Calm and precise. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/browser.png`

A premium app icon for the web browser, 1024x1024, opaque PNG. A beautiful brass and deep blue enamel compass seen straight from above, engraved fine ticks without letters, an orange and white needle pointing up to the right, real domed glass with a soft reflection, set in dark navy leather that fills the whole square. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/editor.png`

A premium app icon for the Text Editor app, 1024x1024, opaque PNG. A cream paper notepad with real paper grain that fills the whole square, faint ruled lines, a dark leather binding strip along the top with neat stitching, and one black and steel fountain pen lying diagonally across the lower right. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/viewer.png`

A premium app icon for the Image Viewer app, 1024x1024, opaque PNG. A thick white photo mat with a bevelled cut window that fills the whole square. In the window, a real landscape photograph of a mountain lake at golden hour. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/calculator.png`

A premium app icon for the Calculator app, 1024x1024, opaque PNG. A classic matte graphite pocket calculator seen straight from the front, filling the whole square, a small dark glass display at the top, sixteen blank soft-touch keys with real depth, and the right column of keys in solid orange. Keys stay blank. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/settings.png`

A premium app icon for the Settings app, 1024x1024, opaque PNG. A precision machined steel gear with a smaller gear meshed beside it, real brushed metal and soft oil sheen, set into a dark graphite metal housing that fills the whole square. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/activity.png`

A premium app icon for the Activity Monitor app, 1024x1024, opaque PNG. A dark instrument panel of matte black metal that fills the whole square, with a round dial: black face, white ticks without numerals, one red needle a little past the middle, domed glass with a soft reflection. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

### `apps/windows.png`

A premium app icon for the window overview (Mission Control), 1024x1024, opaque PNG. Three sheets of thick frosted glass, overlapping neatly and seen straight from the front, with polished edges that catch the light, on a solid deep teal surface that fills the whole square. Photoreal studio product photo, straight from the front, flat view, no tilt and no perspective. The material runs to all four edges and corners: no background, no border, no rounded corners (the system cuts the corners itself). Keep every detail inside the central 80 percent. Soft light from the top left, real reflections, high detail, still easy to read at 44 pixels. Original design, not a copy of any existing app icon. No text, no letters, no numbers, no logo, no sparkles, no purple, no cartoon look.

## 2. Objects (`objects/`)

### `objects/trash_empty.png`

An icon for the empty Trash, 1024x1024 PNG. An empty round wastepaper basket of fine brushed steel mesh, seen straight from the front and very slightly from above. Photoreal studio product photo, centred, the whole object visible with small even space around it. Soft light from the top left, real reflections, high detail, still easy to read at 32 pixels. Transparent background, no floor, no shadow outside the object. Original design. No text, no letters, no logo, no sparkles, no cartoon look.

### `objects/trash_full.png`

An icon for the full Trash, 1024x1024 PNG. The same round wastepaper basket of fine brushed steel mesh as trash_empty, same size, angle and light, now filled with a few crumpled sheets of white paper showing above the rim. Photoreal studio product photo, centred, the whole object visible with small even space around it. Soft light from the top left, real reflections, high detail, still easy to read at 32 pixels. Transparent background, no floor, no shadow outside the object. Original design. No text, no letters, no logo, no sparkles, no cartoon look.

### `objects/folder.png`

An icon for a folder, 1024x1024 PNG. A closed document folder in solid mid blue heavy card stock with real paper grain, a small tab at the top left, one cream sheet just showing behind the front cover. Straight front view. The system recolours this one for other folder colours, so keep it a single colour. Photoreal studio product photo, centred, the whole object visible with small even space around it. Soft light from the top left, real reflections, high detail, still easy to read at 32 pixels. Transparent background, no floor, no shadow outside the object. Original design. No text, no letters, no logo, no sparkles, no cartoon look.

### `objects/document.png`

An icon for a text document, 1024x1024 PNG. One sheet of thick cream paper in portrait shape with a softly folded top right corner, real paper grain and a few faint grey lines standing in for text. Photoreal studio product photo, centred, the whole object visible with small even space around it. Soft light from the top left, real reflections, high detail, still easy to read at 32 pixels. Transparent background, no floor, no shadow outside the object. Original design. No text, no letters, no logo, no sparkles, no cartoon look.

### `objects/picture_file.png`

An icon for a picture file, 1024x1024 PNG. One printed photograph in portrait shape with a white border and a softly folded top right corner, showing a simple real landscape of hills and sky. Photoreal studio product photo, centred, the whole object visible with small even space around it. Soft light from the top left, real reflections, high detail, still easy to read at 32 pixels. Transparent background, no floor, no shadow outside the object. Original design. No text, no letters, no logo, no sparkles, no cartoon look.

### `objects/brand.png`

An icon for the OrangeOS mark, used in the menu bar and at start-up, 1024x1024 PNG. One perfect whole orange with one green leaf, very clean and simple shape that is still clear when it is tiny, real peel texture, soft highlight at the top left. Photoreal studio product photo, centred, the whole object visible with small even space around it. Soft light from the top left, real reflections, high detail, still easy to read at 32 pixels. Transparent background, no floor, no shadow outside the object. Original design. No text, no letters, no logo, no sparkles, no cartoon look.

## 3. Small symbols (`symbols/`)

These are drawn at 14 to 20 points in the menu bar, sidebars and buttons, and the system colours them itself. Image generation is blurry at that size, so write them by hand as SVG:

- `viewBox="0 0 24 24"`, one solid colour `#000000`, transparent background, no gradients, no text elements.
- Solid filled shapes, professional and calm, like the filled symbols on a good phone. Not thin outlines and not thick cartoon strokes.
- Inner details are cut out of the solid shape (the keyhole, the lens, the lines on a sheet).
- Where a symbol must be lines (arrow heads, cross, plus, minus), use strokes 2 units wide with round ends, turned into filled paths.
- Everything inside a 20 x 20 area in the middle; equal visual weight across the set; edges on whole or half units so they stay sharp.
- Original drawings. Do not copy Apple's SF Symbols or any icon font. The Bluetooth and Wi-Fi signs keep their usual shapes.

The 33 names and shapes are in list C above.

## 4. When finished

1. Check that all 51 files exist with the right names, sizes, and transparency (apps opaque, objects transparent).
2. Make `contact-sheet.png` in this folder: every icon on light grey and on dark grey, the app icons at 128 and 44 pixels, the symbols at 40 and 20 pixels, so the set can be judged at the real size.
3. Redo any icon that looks different from the rest or is hard to recognise at the small size.
