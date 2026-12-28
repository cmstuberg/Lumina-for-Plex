# Lumina art

- `icon-original.png`, `splash-original.jpg`: the user's originals, unchanged.
- `icon-master.png`: the original with only the soft floor shadow removed (user, 2026-12-09:
  no built-in floor shadow; the Dock adds its own) and the orange glow around the base
  removed (user, same day: "gone completely"). Only the light beam from the lens is kept. Made with `../tools/remove-floor-shadow.swift` (run on a
  modern Mac: `swiftc -O remove-floor-shadow.swift -o rfs && ./rfs icon-original.png OUTDIR 150 185`;
  it fades soft pixels whose smoothed colour is dark, keeping object edges).
  Every .icns size is scaled down from this master, never redrawn.
- Splash: show the whole image. Screens wider than 16:9 or narrower (4:3 on the 12")
  get dark bars (letterbox/pillarbox), never a crop (user, 2026-12-09).
