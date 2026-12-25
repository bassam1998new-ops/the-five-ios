# Website wordmark identity (review candidate)

The owner selected the compact `five` spelling from the current site, not an abstract symbol,
old numeral icon, or a new palette, on 2026-12-24. Native visual evidence is still required.

## Sources

- [Public master wordmark](https://thefive.space/marketing/v41/brand.png): exact public
  source, 244×62 RGBA, 14,713 bytes; Git blob `1e19d36795366f81868d2060706562cb10761446`,
  SHA256 `e016d5de5dec39f0749c5071bbe960b81c7eb6c778bdb8c9d26b2855db4e68e8`.
  The public header uses a black rendering at 120×30.48 CSS pixels.
- [Public HR suffix](https://thefive.space/marketing/v41/hr-mark.svg): visible
  rounded-stroke letter geometry, Git blob `d95fd0bcd42eab39a818cf3895b656a16ab2b209`.
  The live header places it at 42×30 px, following a 5 px gap.
- `fiveWebsiteCompact`: vectorized, lightly smoothed subpixel contour of the exact
  public master wordmark's right-hand lettering. The app icon uses it centered at
  75% of the 1024-pixel square. The square files do not bake in iOS corners or shadows.
- `fiveWebsiteWorkplace`: new matching rounded-stroke lettering study from the
  chosen board. Only a visual suffix, not an entitlement or claim of launch.
  No customer data is included.
- `dinaWave` and `dinaPortrait`: crops of the website's own pictures of Dina, used by
  `DinaPortrait`. The owner approved them for this public repository on 2026-12-25.
  No other illustration is included.

Use `FiveWebsiteWordmark(product: .hr, height: 28)` (or no suffix for master brand)
where the full lockup fits. Use `FiveWebsiteCompactMark(width: 44)` sparingly when
space is tight. Reserve SF Symbols for functional navigation and status.
The wordmark retains Latin reading order under RTL with one accessible product label.

[Apple asset catalog guidance](https://developer.apple.com/documentation/xcode/configuring-your-app-icon):
the primary app icon is opaque, Dark uses white letters over a transparent field
for the system background, and Tinted is grayscale. iOS controls its masking/depth.
Confirm actual light/dark/tinted Home Screen and Settings icons on an eligible
iOS runtime before claiming visual acceptance. The board's tinted appearance is
illustrative, not a claim of iOS rendering. No signing or distribution is implied.
