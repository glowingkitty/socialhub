# Demo media placeholders

The web and Apple demo can show the fixture content without the bundled demo photos,
post video, or sticker drawings. Layout, image and video viewer navigation, and sticker
sending continue to work. Contact photos added by the user still render. Map tiles,
fonts, UI icons, and generated QR codes are outside this fixture-media switch.

## Enable the mode

- Web defaults to full while the demo file table is shipped. Set
  `VITE_SOCIALHUB_MEDIA=none` to change the server or build default. A valid
  `?media=none` or `?media=full` at initial page load overrides that default and is
  remembered in session storage for the tab. Without the file table, the demo
  always uses placeholders.
- Apple defaults to full when the fixture photos are bundled. Set
  `SOCIALHUB_MEDIA=none` or launch with `-SHMedia none`. The launch argument wins.
  Without the bundled portraits, the demo switches to placeholders automatically.
- Run Linux suites with `scripts/e2b.sh --media full all` and
  `scripts/e2b.sh --media none all`. On Marco's Mac, `apple/scripts/mac-check.sh --media none`
  also runs the UI suite with `SOCIALHUB_MEDIA=none` in the app's launch environment.

## Shared drawing rules

Hash UTF-8 bytes with unsigned 32-bit FNV-1a. Start at `0x811c9dc5`, XOR each
byte and multiply by `0x01000193`, keeping the low 32 bits on each iteration.
Palette order is `#AE5136`, `#167B80`, `#D27B32`, `#6B5CA5`, `#3F7D4E`,
`#2F5D8A`, `#B4476E`, `#8A6A3B`.

- **Avatar** uses the person's ID as its key. Gradient stops are palette entries
  `hash % 8` and `(hash >>> 8) % 8`. If they match, advance the second one by one
  modulo eight. Draw from upper left to lower right (135° in CSS). On the 160×160
  tile, centre 64px white semibold initials. Take the first Unicode letter or
  number in each of the first two whitespace-delimited words, uppercase the result,
  and show a question mark if neither word has one. The host keeps its existing mask,
  dimensions, and rim. This stands in for a removed demo photo only: people without any photo
  show their generated avatar in both modes (`generated-avatars.md`, original, not removable media).
- **Picture** uses `cover/<person-id>`, `post/<post-id>`, `event/<event-id>`,
  `space/<space-id>`, `project/<project-id>`, or `compose/<fixture-photo-name>`.
  Its background is palette entry `hash % 8`. Draw in a 600×400 (landscape),
  300×400 (portrait), or 400×400 (square) frame. The host retains its crop or fit.
  Select the pattern with `(hash >>> 16) % 4`. Paint in white at 22% opacity.
  0 is dots of radius 6 at x and y 20, 60, 100, and so on.
  1 is 8px diagonal strokes from (40k, 0) to (40k − height, height), including
  strokes crossing an edge. 2 is 8px concentric rings centred in the frame,
  every 40px out to the corners. 3 is a 3px orthogonal grid at the dot coordinates.
- **Video** uses the post picture key, or `compose/studio-moment` in the composer.
  The feed retains its existing play overlay. The viewer and composer draw a
  centred black disc at 35% opacity with radius `0.14 × min(width, height)`.
  Draw a white triangle with points (−.35r, −.5r), (−.35r, .5r), (.55r, 0)
  relative to its centre. Opening the viewer still works, with playback controls
  omitted and no video requested.
- **Sticker** hashes `sticker/<pack>/<name>`. On a 160×160 transparent tile, fill
  (8, 8, 144, 144) with 32px corner radius and palette entry `hash % 8`. Paint
  the selected shape in 90% white, using `(hash >>> 16) % 4`: disc of radius 36,
  triangle (80,42) (118,110) (42,110), diamond with vertices 40px from the centre,
  or a ring of radius 34 and stroke 14. The preview, picker and message keep the
  sticker's name and ID.

Asset paths and stable IDs remain in persisted fixture records. Existing copies
of the old paths resolve through the same placeholders in media-off mode. After
reviewing the [inventory](../reports/media-inventory.md), use
`scripts/prepare-public.sh` for a non-destructive preview of removals.
