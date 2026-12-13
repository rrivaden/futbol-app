# Watch UI redesign mock-ups

Layout mock-ups for `.kiro/specs/watch-ui-redesign/design.md`, 42 mm (187 × 223 pt, rendered at 2× = 374 × 446 px) unless the name says 40 mm. `contact-sheet.png` shows them all.

- Made by `make.py` (HTML rendered with headless Chrome, contact sheet with ImageMagick `montage`). Run `python3 make.py` to rebuild.
- The font is DejaVu Sans Condensed as a stand-in for SF Compact (not available on Linux), so widths and weights are close but not exact. The icons are simple stand-ins for the SF Symbols named in the design.
- "10:09" is a placeholder for the system time. The real watch draws it; the app does not.
- The display mask (rounded corners) is approximated with a 20 % corner radius.
- `06-datapage0-garmin-variant.png` is option B of open question Q2 (track along the screen edge, centred score). All other images are option A (native layout, recommended).
- The values are fixtures, not real match data.
- They were drawn for a 144 pt Content_Area (top inset 31 pt). The measured 42 mm inset is 48 pt (design "Decisions after acceptance"), so the watch has less vertical room and smaller Hero sizes (clock 42); the mock-ups show layout and colour, not exact sizes.
- Apple Watch only. The Wear OS screens of the same design have no mock-ups; they are reviewed from the Roborazzi images in `android/wear/src/test/screenshots/` (design "Wear OS", "Testing (Wear OS)").
