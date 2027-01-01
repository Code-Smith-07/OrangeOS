# OrangeOS icons

Artwork and symbols made for OrangeOS. No emoji, icon fonts or Apple assets.
Licensed under the project's MIT license.

| Folder | What it holds | How it is used |
|---|---|---|
| `art/` | Photoreal app icons (opaque squares) and objects such as the folder, document and Trash (transparent), 512 px | Shown in their own colours. The converter cuts every app icon to the same rounded shape and adds its edge light and soft shadow |
| `symbols/` | Solid one-colour symbols on a 24-unit grid | Menu bar, toolbars, sidebars and Settings; the code chooses the colour |
| `cursors/` | The pointer and the resize arrows | Drawn by the window server |

[BRIEF.md](BRIEF.md) is the full description the artwork was generated from:
subject, size, shape and background of each file. `symbols/disk.svg` was added
afterwards, by hand. [DESIGN.md](DESIGN.md) holds the rules of the family.

## Rebuilding

`tools/iconconv/desktop_icons.py` turns these files into
`userland/libs/desktop-ui/icons.bin`, which is checked in, so an ordinary build
needs none of this. On the development Mac:

```sh
python3 -m pip install --target build/svg-tools 'CairoSVG==2.8.2' pillow numpy
PYTHONPATH=build/svg-tools DYLD_FALLBACK_LIBRARY_PATH=/opt/homebrew/lib \
  python3 tools/iconconv/desktop_icons.py
```

To add an icon: put the file in its folder, then add its name at the same place
in `TABLE` (the converter) and `Icon` (`userland/libs/desktop-ui/ui.zig`). The
converter stops if the two lists differ.
