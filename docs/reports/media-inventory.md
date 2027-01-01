# Media inventory (before going public)

Date: 2026-11-23. Scope: every tracked image, video, font, audio and caption file
(`git ls-files` with `png jpg jpeg gif webp avif svg mp4 webm mov ttf otf woff woff2 mp3 wav ogg m4a ico icns pdf vtt`:
**829 files**), the non-media files that belong to them (`frontend/static/proof/*.html|json`),
images embedded in source as data URIs, and images or fonts loaded at runtime from packages or
remote services.

Owner rule (Marco, 23 Nov 2026): the public repo contains **no third-party or externally sourced
images or videos** (stock/platform photos, Creative Commons or other licensed media) and **no
AI-generated images**. Marco approved licensed photos and clips for the new private demo posts only. Remove them along with the existing demo media before publication. Anything whose origin is unknown is treated as "UNKNOWN — remove before public".

Classes: `original-by-Marco`, `generated-by-project-code`, `project-proof-capture`,
`third-party/licensed`, `unknown`. Actions: `keep`, `remove before public`, `DECISION NEEDED`.

## Summary

| Class | Files | Action |
| --- | ---: | --- |
| original-by-Marco (Figma placeholders and shapes, web + Apple copies) | 154 | keep |
| third-party/licensed: Pexels demo post photos, clips and posters (web + Apple copies) | 96 | remove before public |
| generated-by-project-code: AppIcon placeholder | 11 | keep (replace with Marco's icon; generator not tracked) |
| generated-by-project-code: synthetic test clips (`frontend/tests/fixtures/video`) | 2 | generated in E2B |
| generated-by-project-code, AI-authored: stickers (web + Apple) | 36 | remove before public |
| project-proof-capture: `frontend/static/proof` (frames, mp4, vtt) | 312 | remove before public (they show the Unsplash photos) |
| third-party/licensed: Unsplash photos (web + Apple) | 34 | remove before public |
| third-party/licensed: post video derived from an Unsplash photo (web + Apple) | 2 | remove before public |
| third-party/licensed: open-source icon-set glyphs via Figma (web + Apple) | 164 | DECISION NEEDED |
| third-party/licensed: platform logos (phone, Signal, Instagram) via Figma (web + Apple) | 6 | DECISION NEEDED |
| third-party/licensed: Lexend Deca TTF (SIL OFL 1.1, `OFL.txt` tracked) | 4 | keep |
| unknown: unnamed icon glyphs via Figma (web + Apple) | 8 | UNKNOWN — remove before public (DECISION NEEDED: they are used) |
| **Total** | **829** | 480 remove, 178 decision needed, 171 keep |

Plus 5 non-media proof files (`frontend/static/proof/index.html`, `manifest.json`, `review.json`,
`review-react-migration.json`, `filter-navigation-review.json`) that go with the proof captures.

The Apple asset catalog holds **byte copies** of the web files, written by
`frontend/scripts/export-apple-fixtures.mjs` (`Assets.xcassets/{Photos,Stickers,Figma}`,
`Resources/Media`; "Do not edit by hand"). Apple copies share the origin of their web source;
name mapping `/images/marco.jpg → photo-marco`, `/stickers/hello/wave.svg → sticker-hello-wave`,
`/figma/x.svg → figma-x` (`apple/SocialHubKit/Sources/SocialHubKit/Models.swift:326`).

### Design studies added after the inventory snapshot

| Path | Kind | Origin | Class | Action |
| --- | --- | --- | --- | --- |
| [mascot-ideas.pdf](mascot-ideas.pdf) | PDF with embedded vector artwork | Original SVG paths drawn for the mascot brainstorm using SocialHub palette tokens. Includes illustrative UI mock-ups and the existing Lexend Deca font. | generated-by-project-code | keep |
| `frontend/src/lib/components/SheetArt.tsx` | inline SVG | Simple drawings on the refined design's sheets (evening sky, bars, stripes, small map), written in this project's own code. | generated-by-project-code | keep |
| `docs/pictures/**/*.webp` | Pictures of the README and docs pages | Drawn by `frontend/scripts/readme-pictures.mjs`: own drawings, Lucide icons (ISC), Lexend Deca (OFL), and the app screens from `frontend/scripts/landing-screens.mjs` with invented people and places. | generated-by-project-code | keep |

## 1. Photos and video

| Path(s) | Count | Kind | Where used | Origin + evidence | Class | Action |
| --- | ---: | --- | --- | --- | --- | --- |
| `frontend/static/images/{alex,amina,christopher,ellie,jonas,lena,marco,noah,sofia}.jpg` | 9 | JPEG portraits 480×720 (alex 480×320, lena 480×600) | `src/lib/fixtures.ts` (people `avatar`, `me`), `src/lib/population.ts:5,18` (480 generated people reuse them), all avatar `<img>`s; tests: `tests/components/profile-feed.spec.ts:17` (`/images/marco.jpg`), `tests/flows/contact-photo.spec.ts:53` (reads `static/images/lena.jpg` as the upload); Apple: `ContactFormView.swift:156` (`photo-lena` as test photo), `SocialHubKitTests.swift:51` | "Illustrative photographs from Unsplash" (`docs/ui/implementation-brief.md:36`), "Photos are illustrative Unsplash images" (`frontend/README.md:14`); added in `0c6946d` (initial import, 2026-11-14). No per-photo credits or provenance manifest exists in the repo. | third-party/licensed | remove before public |
| `frontend/static/images/{art,city,craft,cycling,dinner,garden,makerspace,workshop}.jpg` | 8 | JPEG scenes 1200×800 | `fixtures.ts` (covers, post `image`, events, spaces, projects), `population.ts:6`, `pages/PostsPage.tsx:174` (`/images/art.jpg` as video poster in the composer), `tests/components/gathering-labels.spec.ts:6` (`/images/craft.jpg`) | same as above | third-party/licensed | remove before public |
| `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-*.imageset/*.jpg` | 17 | copies of the 17 JPEGs | `DemoFixtures.swift` via `AssetName.forWebPath`, Apple UI tests | export script, commit `84008b9` | third-party/licensed | remove before public |
| `frontend/static/media/studio-moment.mp4` | 1 | H.264 540×720, 8 s, AAC tone | post `studio-motion` in `fixtures.ts:17`; `PostCard.preview.ts:4`, `PostMediaViewer.preview.ts:4`; `tests/flows/media-artboards.spec.ts`, `tests/components/appearance.spec.ts:63` | "motion study made locally from the existing art photograph, with a quiet generated tone" (`docs/ui/artboard-coverage.md:33`); `0c6946d` | third-party/licensed (derivative of Unsplash `art.jpg`) | remove before public |
| `apple/SocialHub/Resources/Media/studio-moment.mp4` | 1 | copy | Apple post video | export script, `84008b9` | third-party/licensed | remove before public |

### Expanded demo post media

The 28 photographs and ten source clips below are provided under the [Pexels License](https://www.pexels.com/license/). The demo resizes the photos, transcodes the clips to short silent H.264 files, and takes the corresponding JPEG video poster from the first frame. The Apple export copies those results. Every row is third-party/licensed and marked for removal before publication in `media-remove.txt`; the Apple image sets’ accompanying `Contents.json` files are removed with their JPEGs.

| Web file | Apple file | Source |
| --- | --- | --- |
| `frontend/static/images/demo-posts/folded-light.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-folded-light.imageset/photo-demo-posts-folded-light.jpg` | [Pexels photo](https://www.pexels.com/photo/a-lamp-shade-on-the-counter-14540915/) |
| `frontend/static/images/demo-posts/ink-in-motion.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-ink-in-motion.imageset/photo-demo-posts-ink-in-motion.jpg` | Frame from [Pexels video](https://www.pexels.com/video/stamping-words-by-letters-on-papers-using-a-letter-rubber-stamps-with-ink-3838398/) |
| `frontend/static/media/demo-posts/ink-in-motion.mp4` | `apple/SocialHub/Resources/Media/demo-posts/ink-in-motion.mp4` | [Pexels video](https://www.pexels.com/video/stamping-words-by-letters-on-papers-using-a-letter-rubber-stamps-with-ink-3838398/) |
| `frontend/static/images/demo-posts/balcony-morning.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-balcony-morning.imageset/photo-demo-posts-balcony-morning.jpg` | [Pexels photo](https://www.pexels.com/photo/green-seedlings-growing-in-pots-7728012/) |
| `frontend/static/images/demo-posts/sunday-waterline.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-sunday-waterline.imageset/photo-demo-posts-sunday-waterline.jpg` | [Pexels photo](https://www.pexels.com/photo/lake-and-forest-in-park-17413030/) |
| `frontend/static/images/demo-posts/elba-evening.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-elba-evening.imageset/photo-demo-posts-elba-evening.jpg` | [Pexels photo](https://www.pexels.com/photo/cityscape-with-ships-and-boats-in-elbe-river-port-hamburg-germany-17458974/) |
| `frontend/static/images/demo-posts/paper-moons.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-paper-moons.imageset/photo-demo-posts-paper-moons.jpg` | Frame from [Pexels video](https://www.pexels.com/video/a-person-is-cutting-out-paper-with-scissors-4965871/) |
| `frontend/static/media/demo-posts/paper-moons.mp4` | `apple/SocialHub/Resources/Media/demo-posts/paper-moons.mp4` | [Pexels video](https://www.pexels.com/video/a-person-is-cutting-out-paper-with-scissors-4965871/) |
| `frontend/static/images/demo-posts/canal-before-coffee.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-canal-before-coffee.imageset/photo-demo-posts-canal-before-coffee.jpg` | [Pexels photo](https://www.pexels.com/photo/bicycle-on-a-bridge-over-the-river-in-city-14983029/) |
| `frontend/static/images/demo-posts/trams-on-paper.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-trams-on-paper.imageset/photo-demo-posts-trams-on-paper.jpg` | [Pexels photo](https://www.pexels.com/photo/urban-street-scene-in-cologne-germany-30001958/) |
| `frontend/static/images/demo-posts/clay-dust.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-clay-dust.imageset/photo-demo-posts-clay-dust.jpg` | [Pexels photo](https://www.pexels.com/photo/collection-of-handmade-ceramic-tableware-in-workshop-29286723/) |
| `frontend/static/images/demo-posts/cafe-window.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-cafe-window.imageset/photo-demo-posts-cafe-window.jpg` | Frame from [Pexels video](https://www.pexels.com/video/charming-pedestrian-street-in-historic-lisbon-35551190/) |
| `frontend/static/media/demo-posts/cafe-window.mp4` | `apple/SocialHub/Resources/Media/demo-posts/cafe-window.mp4` | [Pexels video](https://www.pexels.com/video/charming-pedestrian-street-in-historic-lisbon-35551190/) |
| `frontend/static/images/demo-posts/north-on-paper.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-north-on-paper.imageset/photo-demo-posts-north-on-paper.jpg` | [Pexels photo](https://www.pexels.com/photo/buildings-in-hamburg-at-night-20348004/) |
| `frontend/static/images/demo-posts/new-bed.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-new-bed.imageset/photo-demo-posts-new-bed.jpg` | [Pexels photo](https://www.pexels.com/photo/lush-raised-garden-beds-with-varied-vegetation-38843811/) |
| `frontend/static/images/demo-posts/drying-rack.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-drying-rack.imageset/photo-demo-posts-drying-rack.jpg` | [Pexels photo](https://www.pexels.com/photo/clean-fabric-drying-on-clothesline-on-sunny-day-6850575/) |
| `frontend/static/images/demo-posts/night-side.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-night-side.imageset/photo-demo-posts-night-side.jpg` | Frame from [Pexels video](https://www.pexels.com/video/close-up-view-of-a-spinning-vinyl-5983035/) |
| `frontend/static/media/demo-posts/night-side.mp4` | `apple/SocialHub/Resources/Media/demo-posts/night-side.mp4` | [Pexels video](https://www.pexels.com/video/close-up-view-of-a-spinning-vinyl-5983035/) |
| `frontend/static/images/demo-posts/keep-a-seat.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-keep-a-seat.imageset/photo-demo-posts-keep-a-seat.jpg` | [Pexels photo](https://www.pexels.com/photo/plates-and-glasses-on-a-dining-table-11368648/) |
| `frontend/static/images/demo-posts/window-notes.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-window-notes.imageset/photo-demo-posts-window-notes.jpg` | [Pexels photo](https://www.pexels.com/photo/staircase-with-tiled-floor-in-sunlight-6051049/) |
| `frontend/static/images/demo-posts/espresso-sketch.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-espresso-sketch.imageset/photo-demo-posts-espresso-sketch.jpg` | [Pexels photo](https://www.pexels.com/photo/artistic-workspace-with-sketchbook-and-coffee-34713672/) |
| `frontend/static/images/demo-posts/school-of-sardines.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-school-of-sardines.imageset/photo-demo-posts-school-of-sardines.jpg` | [Pexels photo](https://www.pexels.com/photo/sardine-tin-and-lemons-in-cozy-kitchen-setting-33315763/) |
| `frontend/static/images/demo-posts/lake-after-rain.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-lake-after-rain.imageset/photo-demo-posts-lake-after-rain.jpg` | Frame from [Pexels video](https://www.pexels.com/video/ripples-on-the-body-of-water-5207715/) |
| `frontend/static/media/demo-posts/lake-after-rain.mp4` | `apple/SocialHub/Resources/Media/demo-posts/lake-after-rain.mp4` | [Pexels video](https://www.pexels.com/video/ripples-on-the-body-of-water-5207715/) |
| `frontend/static/images/demo-posts/candle-test.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-candle-test.imageset/photo-demo-posts-candle-test.jpg` | [Pexels photo](https://www.pexels.com/photo/candle-making-supplies-on-wooden-table-5760790/) |
| `frontend/static/images/demo-posts/after-last-tram.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-after-last-tram.imageset/photo-demo-posts-after-last-tram.jpg` | [Pexels photo](https://www.pexels.com/photo/tram-on-a-city-street-at-night-12625335/) |
| `frontend/static/images/demo-posts/parade-of-leaves.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-parade-of-leaves.imageset/photo-demo-posts-parade-of-leaves.jpg` | [Pexels photo](https://www.pexels.com/photo/autumn-leaves-fallen-on-ground-6785687/) |
| `frontend/static/images/demo-posts/floating-dots.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-floating-dots.imageset/photo-demo-posts-floating-dots.jpg` | Frame from [Pexels video](https://www.pexels.com/video/person-using-soldering-iron-while-repairing-circuit-board-7314033/) |
| `frontend/static/media/demo-posts/floating-dots.mp4` | `apple/SocialHub/Resources/Media/demo-posts/floating-dots.mp4` | [Pexels video](https://www.pexels.com/video/person-using-soldering-iron-while-repairing-circuit-board-7314033/) |
| `frontend/static/images/demo-posts/riverside-rails.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-riverside-rails.imageset/photo-demo-posts-riverside-rails.jpg` | [Pexels photo](https://www.pexels.com/photo/tram-on-street-in-prague-czech-republic-5851042/) |
| `frontend/static/images/demo-posts/low-tide.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-low-tide.imageset/photo-demo-posts-low-tide.jpg` | [Pexels photo](https://www.pexels.com/photo/river-port-on-elbe-hamburg-germany-17458960/) |
| `frontend/static/images/demo-posts/mend-together.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-mend-together.imageset/photo-demo-posts-mend-together.jpg` | [Pexels photo](https://www.pexels.com/photo/hand-tools-on-wooden-workbench-in-workshop-35675919/) |
| `frontend/static/images/demo-posts/paper-terraces.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-paper-terraces.imageset/photo-demo-posts-paper-terraces.jpg` | [Pexels photo](https://www.pexels.com/photo/cityscape-of-porto-city-in-portugal-6028080/) |
| `frontend/static/images/demo-posts/shadow-count.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-shadow-count.imageset/photo-demo-posts-shadow-count.jpg` | Frame from [Pexels video](https://www.pexels.com/video/people-with-shadows-while-walking-in-slow-motion-on-pavement-4698492/) |
| `frontend/static/media/demo-posts/shadow-count.mp4` | `apple/SocialHub/Resources/Media/demo-posts/shadow-count.mp4` | [Pexels video](https://www.pexels.com/video/people-with-shadows-while-walking-in-slow-motion-on-pavement-4698492/) |
| `frontend/static/images/demo-posts/small-pot-lid.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-small-pot-lid.imageset/photo-demo-posts-small-pot-lid.jpg` | [Pexels photo](https://www.pexels.com/photo/ceramic-bowls-on-wooden-table-14320922/) |
| `frontend/static/images/demo-posts/steam-lines.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-steam-lines.imageset/photo-demo-posts-steam-lines.jpg` | Frame from [Pexels video](https://www.pexels.com/video/pouring-coffee-in-the-cup-4134233/) |
| `frontend/static/media/demo-posts/steam-lines.mp4` | `apple/SocialHub/Resources/Media/demo-posts/steam-lines.mp4` | [Pexels video](https://www.pexels.com/video/pouring-coffee-in-the-cup-4134233/) |
| `frontend/static/images/demo-posts/green-tiles.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-green-tiles.imageset/photo-demo-posts-green-tiles.jpg` | [Pexels photo](https://www.pexels.com/photo/colorful-old-town-buildings-in-cologne-germany-37283498/) |
| `frontend/static/images/demo-posts/colour-stripes.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-colour-stripes.imageset/photo-demo-posts-colour-stripes.jpg` | [Pexels photo](https://www.pexels.com/photo/tranquil-autumn-lake-at-sunset-34634458/) |
| `frontend/static/images/demo-posts/soup-tally.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-soup-tally.imageset/photo-demo-posts-soup-tally.jpg` | Frame from [Pexels video](https://www.pexels.com/video/stirring-hearty-vegetable-soup-on-stove-29868246/) |
| `frontend/static/media/demo-posts/soup-tally.mp4` | `apple/SocialHub/Resources/Media/demo-posts/soup-tally.mp4` | [Pexels video](https://www.pexels.com/video/stirring-hearty-vegetable-soup-on-stove-29868246/) |
| `frontend/static/images/demo-posts/wrapping-paper-test.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-wrapping-paper-test.imageset/photo-demo-posts-wrapping-paper-test.jpg` | [Pexels photo](https://www.pexels.com/photo/wooden-letter-stamps-on-brown-papers-3838325/) |
| `frontend/static/images/demo-posts/two-layers.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-two-layers.imageset/photo-demo-posts-two-layers.jpg` | [Pexels photo](https://www.pexels.com/photo/artisan-handcrafted-paper-printing-process-32650609/) |
| `frontend/static/images/demo-posts/tile-rhythm.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-tile-rhythm.imageset/photo-demo-posts-tile-rhythm.jpg` | Frame from [Pexels video](https://www.pexels.com/video/intricate-mosaic-pattern-being-crafted-with-precision-37160827/) |
| `frontend/static/media/demo-posts/tile-rhythm.mp4` | `apple/SocialHub/Resources/Media/demo-posts/tile-rhythm.mp4` | [Pexels video](https://www.pexels.com/video/intricate-mosaic-pattern-being-crafted-with-precision-37160827/) |
| `frontend/static/images/demo-posts/gathering-swipe.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-gathering-swipe.imageset/photo-demo-posts-gathering-swipe.jpg` | [Pexels photo](https://www.pexels.com/photo/assortment-of-vintage-postcards-with-handwritten-notes-37947894/) |
| `frontend/static/images/demo-posts/far-shore.jpg` | `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-demo-posts-far-shore.imageset/photo-demo-posts-far-shore.jpg` | [Pexels photo](https://www.pexels.com/photo/autumn-trees-reflecting-in-the-lake-19141790/) |

### Test clips (generated)

| Path | Kind | Where used | Origin | Class | Action |
| --- | --- | --- | --- | --- | --- |
| `frontend/tests/fixtures/video/iphone-hevc.mov` | HEVC (hvc1) 1920×1080 with 90° display rotation, 1.5 s, AAC sine tone, QuickTime | `tests/flows/iphone-video.spec.ts` | ffmpeg `testsrc2` pattern and `sine`, written by `frontend/scripts/make-video-fixtures.sh` (2026-11-28) | generated-by-project-code | generated in E2B |
| `frontend/tests/fixtures/video/h264.mp4` | H.264 1280×720, 1.5 s, AAC sine tone | same | same script | generated-by-project-code | generated in E2B |

### Demo chat photos for media sync (generated at runtime, no files)

| Path | Kind | Where used | Origin | Class | Action |
| --- | --- | --- | --- | --- | --- |
| none (drawn on a canvas by `frontend/src/lib/demo-media-sync.ts`) | JPEG gradients with a sun and hills, blurred previews, a WAV sine tone | the demo's media-sync fixtures (`?media-demo`), `tests/flows/media-sync.spec.ts`, `frontend/scripts/proof-steps/media-sync.mjs`; previews in `ChatMediaGrid.preview.ts`, `StorageSettings.preview.ts` (inline SVG gradients) | drawn by this project's code (2026-12-06) | generated-by-project-code | keep |

## 2. Stickers

| Path(s) | Count | Kind | Where used | Origin + evidence | Class | Action |
| --- | ---: | --- | --- | --- | --- | --- |
| `frontend/static/stickers/{hello,garden,makers}/*.svg` | 18 | hand-written SVG (paths + Arial text) | `src/lib/stickers.ts:16` (`/stickers/${pack}/${name}.svg`), `components/EmojiPanel.tsx:192,214`, `MessageBubble.tsx`, `MessageBubble.preview.ts:2`; `tests/flows/chat-composer.spec.ts:171` | "original, drawn for this prototype as simple SVGs" (`stickers.ts` header); "three demo packs drawn for this prototype" (`docs/reports/add-contact-flow.md:381`); added in `f3456ee` by an AI agent session | generated-by-project-code (AI-authored artwork) | remove before public (owner: no AI-generated art) |
| `apple/.../Assets.xcassets/Stickers/sticker-*.imageset/*.svg` | 18 | copies | Apple sticker panel; `SocialHubUITests/ChatsUITests.swift:48` (`sticker-hello-*`) | export script | generated-by-project-code (AI-authored) | remove before public |

## 3. Figma exports (`frontend/static/figma`, 166 files; Apple `Assets.xcassets/Figma`, 166 copies)

All exported from Marco's Figma file (initial import `0c6946d`; `docs/ui/design-details.md`,
`.agents/skills/figma-reference`). File names are `<artboard>-<Figma layer name>.svg|png`. When
a Figma layer carries an Iconify-style set name (`bi`, `boxicons`, `fa-solid`, …) the glyph was
placed from that public icon set, so the drawing is third-party even though the file came from
Marco's Figma. **Only 25 of the 166 files are referenced by code** (22 in `Icon.tsx`, 3 platform logos); the rest are unused
duplicates per artboard (unused counts below).

### 3a. Original shapes and placeholders (keep)

| Files | Count (web) | Kind | Where used | Class | Action |
| --- | ---: | --- | --- | --- | --- |
| `*-imgEllipse1.png`, `*-ellipse15.png`, `*-imgEllipse15.png`, `*-rectangle36.png`, `*-imgRectangle39.png`, `chats-detail-profileimage.png`, `contact-form-rectangle52.png`, `contact-scan-ellipse5.png` | 19 | PNG checkerboard / plain circle placeholders (4 distinct images by md5) | unused | original-by-Marco | keep |
| `*-ellipse{4,5,6,7,11,12,16}.svg`, `*-rectangle37.svg`, `*-imgRectangle40.svg`, `*-imgBackgroundimage.svg`, `chats-detail-union.svg`, `chats-detail-other-user-mobile.svg` | 30 | grey shapes / bubbles | unused | original-by-Marco | keep |
| `*-imgGroup1.svg`, `*-imgGroup2.svg`, `chats-detail-group2.svg`, `chats-list-group1.svg` | 9 | shadowed grey circle | unused | original-by-Marco | keep |
| `*-imgButtonAdd{Post,Event,Person}.svg`, `chats-list-button-add-chat.svg` | 6 | add button | unused | original-by-Marco | keep |
| `people-imgGroup.svg` and 5 identical "Group" files (`chats-detail-group3`, `chats-list-group`, `events/posts/spaces-imgGroup`) | 6 | three dots ("more") | `people-imgGroup.svg` → `Icon.tsx` `more`; Apple `figma-people-imgGroup` | original-by-Marco | keep |
| `profile-share-clip-path-group{,1..7}.svg` | 8 | QR-code mock (dots and corner squares) | unused (real QR codes are generated at runtime) | original-by-Marco (QR art from the design) | keep |

Subtotal 58 web + 58 Apple, plus 19 web + 19 Apple PNGs = **154** original files.

### 3b. Icon-set glyphs placed via Figma (DECISION NEEDED: redraw, or keep with a licence notice)

Licences are the commonly published licences of each set; they were **not verified** against
the exact version used in Figma.

| Set (layer prefix) | Files (web) | Used by code | Commonly published licence |
| --- | ---: | --- | --- |
| Bootstrap Icons (`bi-chat-dots-fill`) | 9 | `people-imgBiChatDotsFill` → `Icon.tsx` `chats` | MIT |
| Boxicons (`boxicons-calendar-event-filled`, `bxs-comment`, `bxs-comment1`) | 9 + 6 | `people-imgBoxiconsCalendarEventFilled` (`events`), `posts-imgBxsComment` (`comment`), `posts-imgBxsComment1` (`miniComment`) | MIT (older releases CC BY 4.0; unverified) |
| Elusive Icons (`el-map-marker`) | 9 | `people-imgElMapMarker` (`spaces`) | SIL OFL 1.1 (unverified) |
| Famicons (`famicons-globe-outline`) | 9 | `people-imgFamiconsGlobeOutline` (`posts`) | MIT |
| Fluent UI System Icons (`fluent-people-community16filled`) | 9 | `people-imgFluentPeopleCommunity16Filled` (`people`) | MIT |
| Font Awesome Free (`fa-search`, `fa-solid-microphone`) | 2 | `desktop-imgFaSearch` (`search`), `chats-detail-fa-solid-microphone` (`microphone`) | icons CC BY 4.0 (attribution required) |
| Gridicons (`gridicons-attachment`) | 1 | `chats-detail-gridicons-attachment` (`attachment`) | GPL-2.0-or-later (unverified) |
| WeUI icons (`weui-back-filled`) | 4 | `chats-detail-…`, `profile-member-…`, `profile-share-weui-back-filled` (`back`, `memberBack`, `profileBack`) | MIT (unverified) |
| Ant Design Icons (`ant-design-heart-filled`) | 3 | `posts-imgAntDesignHeartFilled` (`heart`) | MIT |
| NRK Core Icons (`nrk-ai-solid`, `nrk-ai-solid1`) | 6 | `posts-imgNrkAiSolid` (`ai`) | unknown / unverified (reported CC BY 4.0) |
| Clarity Icons (`clarity-share-solid`, `clarity-notification-solid`) | 7 | `people-imgClarityShareSolid` (`share`) | MIT |
| AtIcons (`at-icons-filter`) | 6 | `people-imgAtIconsFilter` (`filter`), `chats-list-at-icons-filter` (`chatFilter`) | unknown / unverified |
| Composites: `chats-detail-group59.svg` (circle + `fa-solid:microphone`), `chats-detail-group61.svg` (circle + `gridicons:attachment`) | 2 | unused | as their glyph sets |

Subtotal 82 web + 82 Apple = **164**. Code use: `frontend/src/lib/components/Icon.tsx:32-117`
(the `Icon` artwork table); Apple uses the same names (`"figma-…"` strings in Swift, 23 names).
64 of the 82 web files are unused duplicates (18 are used).

### 3c. Platform logos via Figma (DECISION NEEDED)

| Files | Kind | Where used | Class | Action |
| --- | --- | --- | --- | --- |
| `profile-share-group49.svg` (phone handset), `profile-share-group50.svg` (Signal logo), `profile-share-group51.svg` (Instagram logo), each in a grey circle | 3 web + 3 Apple | `components/PlatformIcon.tsx:16-18`, `components/ShareProfile.tsx:79-89`, `lib/contact-links.ts:38,44`, `scripts/deployment-smoke.mjs`; Apple `ProfileLogic.swift` | third-party/licensed (Signal and Instagram are trademarks; the phone glyph's source is unknown) | DECISION NEEDED (trademark logos used nominatively next to account links; or redraw as neutral glyphs) |

### 3d. Unnamed glyphs of unknown source

| Files | Kind | Where used | Class | Action |
| --- | --- | --- | --- | --- |
| `chats-detail-group1.svg` | emoji glyph | `Icon.tsx` `emoji`; Apple | unknown | UNKNOWN — remove before public (used: needs a replacement first) |
| `contact-form-group.svg` | camera glyph | `Icon.tsx` `camera`; Apple | unknown | UNKNOWN — remove before public (used) |
| `desktop-imgMaskGroup.svg` | settings glyph | `Icon.tsx` `settings`; Apple | unknown | UNKNOWN — remove before public (used) |
| `chats-detail-group.svg` | two-path glyph | unused | unknown | UNKNOWN — remove before public |

4 web + 4 Apple = **8**. The Figma layers are named only "Group"; they look like icon-set
glyphs whose set name was lost. Marco can confirm whether he drew them.

## 4. Proof captures (`frontend/static/proof`, 312 media files + 5 html/json)

| Path(s) | Count | Kind | Where used | Origin + evidence | Class | Action |
| --- | ---: | --- | --- | --- | --- | --- |
| `frontend/static/proof/frames/<flow>-<device>/frame-NN.{jpg,png}` | 246 (189 jpg, 57 png) | review frames from recordings | `proof/index.html` | written by `frontend/scripts/proof.mjs:8` (`output=static/proof`); commits `0c6946d`, `f3456ee` | project-proof-capture | remove before public |
| `frontend/static/proof/*.mp4` | 33 | Playwright interaction recordings | `proof/index.html` | `proof.mjs` | project-proof-capture | remove before public |
| `frontend/static/proof/*.vtt` | 33 | WebVTT captions | `proof/index.html` | `proof.mjs` | project-proof-capture | remove before public |
| `frontend/static/proof/{index.html,manifest.json,review.json,review-react-migration.json,filter-navigation-review.json}` | 5 | gallery page + review data | linked from `components/AppShell.tsx:550` (`/proof/index.html`), checked by `scripts/deployment-smoke.mjs:5`, summarised by `scripts/summarize-framework-benchmark.mjs:61` | `proof.mjs` | project-proof-capture | remove before public (and drop the link/smoke check) |

The captures were made by this project's own tooling, but **they show the Unsplash photos and
the AI-authored stickers**, so they carry the same third-party content.

**Should proof be tracked at all? No.** Recommendation:
- Stop writing proof into `frontend/static/` (change `proof.mjs` output to
  `test-results/proof/`, which `.gitignore` already covers) and remove the in-app gallery link.
- The current proof rule (AGENTS.md "Proof on Discord") already keeps captures in
  `test-results/` / `.local/` and sends them only to the owner's private channel; tracked proof
  is a leftover from the October workflow.
- Proof regenerated in media-off mode contains only original art and could be published, but
  it still bloats the repo; keep it out of git.

## 5. App icon and fonts

| Path(s) | Count | Kind | Where used | Origin + evidence | Class | Action |
| --- | ---: | --- | --- | --- | --- | --- |
| `apple/SocialHub/Resources/Assets.xcassets/AppIcon.appiconset/*.png` | 11 | "S" in a cream circle on terracotta, 16–1024 px | Apple app icon (`Contents.json`) | "fix(apple): add placeholder app icon" (`487abea`, Claude session), sizes added in `2225998`; no generator script tracked | generated-by-project-code | keep; replace with Marco's icon before release, or track the generator |
| `frontend/static/pwa/icon-{192,512}.png` | 2 | Cream S mark on terracotta | Browser installation icons | Existing project-generated Apple app icon, resized to 192 px and copied at 512 px | generated-by-project-code | keep |
| `apple/SocialHub/Resources/Fonts/LexendDeca-{Regular,Medium,SemiBold,Bold}.ttf` | 4 | TrueType | `apple/project.yml:53` `UIAppFonts` | Lexend Deca, The Lexend Project Authors (Google Fonts); `84008b9` | third-party/licensed, **SIL OFL 1.1**; `apple/SocialHub/Resources/Fonts/OFL.txt` is tracked alongside | keep |
| `crates/socialhub-server/assets/email/LexendDeca-{Regular,SemiBold,Bold}.woff2` | 3 | woff2 | `email/brand.rs`, inside every email | Latin subsets of the TTF files above | third-party/licensed, **SIL OFL 1.1**; `OFL.txt` beside them | keep |
| Web fonts (not tracked): `@fontsource/lexend-deca@5.3.0` (400/500/600/700, `src/main.tsx:2-5`) | – | woff2 from npm | all web text | npm package | third-party/licensed, SIL OFL 1.1 | keep (licence ships in the package) |
| `@fontsource/inter@5.3.0` (dependency in `frontend/package.json`) | – | npm | **not imported** anywhere in `frontend/src` | npm package | third-party/licensed, SIL OFL 1.1 | keep or drop the unused dependency |

No audio files are tracked; the only audio is the AAC track inside `studio-moment.mp4`.

## 6. Images embedded in source (data URIs)

| Location | Kind | Origin | Class | Action |
| --- | --- | --- | --- | --- |
| `frontend/src/lib/components/CommunityLeaflet.tsx:37`, `PlaceMap.tsx:25` | 1×1 transparent GIF (failed-tile fallback) | code | generated-by-project-code | keep |
| `frontend/src/lib/contact-cards.ts:15-24` | SVG data-URI avatar (initials) and cover for saved contacts without a photo | code | generated-by-project-code | keep |
| `frontend/scripts/compare-apple-screenshots.mjs:69` | base64 PNGs built at runtime for the comparison report | runtime screenshots | generated-by-project-code | keep (output is not tracked) |
| QR images (`qrcode` package, e.g. `backend/AccountGate.tsx:163`, ShareProfile) | generated at runtime | code | generated-by-project-code | keep |
| `frontend/src/lib/components/PersonIcon.tsx` (inline SVG) and its SwiftUI twin in `apple/` | person silhouette (circle head, rounded shoulders) for the own profile before this device has an identity, and for banners without a person; drawn for SocialHub on 27 Nov 2026 | code | original (project code) | keep |
| Generated default avatars: `crates/socialhub-client-core/src/avatar.rs` (reference), `frontend/src/lib/generated-avatar.ts` (SVG data URI), `apple/SocialHubKit/Sources/SocialHubKit/GeneratedAvatar.swift` + `apple/SocialHub/Sources/Design/GeneratedAvatarView.swift` | identicon per identity without a photo: palette colour + mirrored 5×5 white grid from SHA-256 of the public signing key (`docs/specs/generated-avatars.md`, 30 Nov 2026); nothing is stored or shipped | code | generated-by-project-code | keep |
| `frontend/src/lib/components/CallIcons.tsx` (inline SVG) | call icons (handset, hang up, microphone, minimise, lock, relay), drawn for SocialHub on 29 Nov 2026; the Apple app uses SF Symbols for the same controls | code | original (project code) | keep |
| `frontend/src/lib/components/CallScreen.preview.ts` | SVG data-URI initials avatar for the call previews | code | generated-by-project-code | keep |
| `frontend/src/lib/calls/ringtone.ts`, `apple/SocialHubKit/Sources/SocialHubKit/CallTones.swift` | ring, ringback (425 Hz, 1 s on, 4 s off), connect chime, busy/declined/ended tones, synthesised as sine waves in code (Web Audio oscillators; PCM played by `CallTonePlayer.swift`), no audio files; iPhone and iPad ring incoming calls with the system CallKit ringtone | code | generated-by-project-code | keep |
| `frontend/src/lib/calls/demo-media.ts` | the demo's video: a canvas camera (initial on a drifting gradient) and a canvas shared screen (a drawn document), generated at runtime; the Apple demo draws the same in SwiftUI (`CallViews.swift` `DemoVideoView`, `DemoScreenView`) | code | generated-by-project-code | keep |
| `frontend/src/lib/components/CallIcons.tsx` additions (30 Nov 2026) | video, video off, flip camera, share screen, zoom in/out/fit icons, drawn for SocialHub | code | original (project code) | keep |
| `frontend/src/lib/components/CallIcons.tsx` addition (5 Dec 2026) | transcribe icon (speech bubble with two text lines) for call transcription, drawn for SocialHub; Apple uses the SF Symbol `text.bubble` | code | original (project code) | keep |

No other `data:image` occurrences in `frontend/src`, `frontend/scripts`, `frontend/tests`,
`apple/`, `web/`, `crates/`, `tests/`, `infra/` or `scripts/`.

## 7. Runtime images from packages and remote services (not tracked)

| Source | Where | Licence / terms | Note |
| --- | --- | --- | --- |
| OpenStreetMap tiles `https://tile.openstreetmap.org/{z}/{x}/{y}.png` (`src/lib/places.ts:17`) | `CommunityLeaflet.tsx`, `PlaceMap.tsx`, `PeopleMap.tsx`, and the server's `catalog_map_images.rs` for Events and Spaces card images | © OpenStreetMap contributors, ODbL; tile usage policy; attribution shown on the map or card image | Third-party, loaded at runtime. The server caches static catalog images outside the repo. Web and Apple use the same card images. The interactive Apple maps use MapKit. Available in both media modes. |
| `simple-icons@16.36.0` WhatsApp and Telegram glyphs (`components/PlatformIcon.tsx:1`) | contact links | CC0 (icons); the logos are trademarks of their owners | inline SVG paths from npm, not tracked |
| Face models for profile verification: OpenCV Zoo YuNet `face_detection_yunet_2023mar.onnx` (MIT) and SFace `face_recognition_sface_2021dec` (Apache-2.0), served as the packed `face_recognition_sface_2021dec.shface` made by `face-pack` (`scripts/build-face.sh`; `frontend/scripts/fetch-face-models.mjs`) | `frontend/static/models/face/` (git-ignored), Apple bundle `FaceModels/` | MIT (YuNet), Apache-2.0 (SFace) | model weights, not media; fetched/packed at build time with pinned SHA-256, not committed. Not images: media-off mode is unaffected. |
| Whistle speech model `whistle.cact` for rough browser transcripts (Apache-2.0, Cactus Compute; not media, listed like the face models) | `frontend/static/models/whistle/` at build time (`frontend/scripts/fetch-whistle-model.mjs`, SHA-256 pinned), loaded only on "Transcribe here" | Apache-2.0; notice required in the acknowledgements | git-ignored, never committed |
| Silero VAD model `silero_vad_16k_op15.onnx` for shortening long pauses in voice messages before sending (MIT, Silero Team; not media, listed like the face models) | `frontend/static/models/vad/` at build time (`frontend/scripts/fetch-vad-model.mjs`, SHA-256 pinned) and compiled into the Apple core by `apple/scripts/build-core.sh` | MIT; notice required in the acknowledgements | git-ignored, never committed |
| `leaflet@1.9.4` CSS (`leaflet/dist/leaflet.css`) | maps | BSD-2-Clause | the CSS references Leaflet's marker/layer PNGs; the app uses its own `divIcon` pins, so those images are not requested |

`web/` (legacy static client: `index.html`, `app.js`, `client.js`, `style.css`) contains no
images. `crates/`, `docs/`, `tests/` and `infra/` contain no tracked media and no remote image URLs.

## Media-off mode and removal

- Placeholder rules (palette, FNV-1a hash, patterns, initials) for web and Apple:
  [docs/specs/media-placeholders.md](../specs/media-placeholders.md).
- Files to delete before going public: [media-remove.txt](media-remove.txt) (globs).
- Media allowed to remain: [media-allowlist.txt](media-allowlist.txt).
- `scripts/prepare-public.sh` (dry run by default, `--apply` deletes per the manifest and checks
  the tree). It does not touch git history: the public repo still needs fresh squashed history
  or a filter-repo rewrite approved by Marco, because every removed file stays in the old commits.

Open decisions for Marco: the 164 icon-set glyphs (3b), the 6 platform logos (3c), the 8
unknown glyphs that are in use (3d), and a real app icon.

The demo post composer adds no repository media. Attachments are chosen or captured
locally, and automated checks generate their test files at runtime.

Added 28 Nov 2026 (all made by this project's code, no external media):

- `frontend/src/lib/components/profile-image-preview.ts`: original SVG drawings generated in
  code (a simple portrait, a landscape and, since 5 Dec 2026, a wide colour-quadrant test card
  for the crop editor) used only by the profile photo, background and crop editor previews.
- `frontend/src/lib/components/post-preview-media.ts`: generated colour-band media for the AI
  label and paging previews.
- Posting, profile photo and moderation tests draw their images at run time (solid colours,
  blocks, a checkerboard test pattern for the CSAM mock); nothing is committed.
- `apple/SocialHub/Sources/Features/Profile/ProfileImageViews.swift`: the Apple previews draw the
  same original portrait and landscape at run time with CoreGraphics; no file is committed.

## Added 5 Dec 2026: Apple Watch wireframes (not counted in the totals above)

| Files | Count | Kind | Where used | Class | Action |
| --- | ---: | --- | --- | --- | --- |
| `docs/design/watch-wireframes/01.png` … `12.png` | 12 | Marco's Figma wireframe screenshots (some contain the same icon glyphs and platform logos as the other Figma assets) | design reference only (`docs/handovers/apple-watch-wireframes.md`) | original-by-Marco | removed from the publication tree |

Added 5 Dec 2026 (Apple Watch rebuild): the watch app adds no media files. It bundles the
existing iOS fixtures, Lexend Deca, demo media and legal texts (`apple/project.yml`), and draws its
QR code at run time with `QRCodeMatrix` (SocialHubKit).

The staging App Review fixture generates `canal-dusk.jpg` in memory in
`crates/socialhub-server/examples/staging_review_fixture.rs`. All pixels are drawn by project
code. The fixture is uploaded as a met-only encrypted post during account setup.


### Document attachment fixtures

The PDF in `frontend/src/lib/components/ChatPdfViewer.preview.ts` and the Office and SVG examples
in `frontend/tests/fixtures/document-attachments.mjs` are original synthetic data generated by
project code for tests and proof. Apple uses equivalent synthetic examples in
`DocumentAttachmentFixtures.swift`. The app rasterizes user-provided previews at runtime.
PDF.js supplies its bundled rendering resources as a software dependency.

### Publication preflight cleanup

- Removed three internal SocialHub report attachments from the publication tree.
  They were `misuse-threat-assessment-summary.pdf`, `naming-round-4.pdf` and
  `naming-round-5.pdf` under `docs/reports/`.
- The two PWA icons under `frontend/static/pwa/` are project-generated icon variants.
  The seven files under `frontend/tests/fixtures/stickers/` are synthetic media generated by
  `scripts/stickers/make-fixtures.sh`. The media allowlist records the exact paths.

The browser and Rust test setup generates the two phone video clips and the synthetic
`frontend/tests/fixtures/stickers/video.webm` in E2B. The video outputs are ignored by Git.
## Cross-post platform marks

The SVGs in `frontend/src/lib/components/crosspost-icons/` and their identical copies in
`apple/SocialHub/Resources/Assets.xcassets/crosspost-*.imageset/` are from
[Simple Icons 16.0.0](https://github.com/simple-icons/simple-icons/tree/16.0.0/icons).
LinkedIn is from the [13.21.0 archive](https://github.com/simple-icons/simple-icons/blob/13.21.0/icons/linkedin.svg).
The set is distributed under [CC0-1.0](https://github.com/simple-icons/simple-icons/blob/16.0.0/LICENSE.md).
The audience picker and post details share the same platform marks. The logos identify post
destinations and remain their owners’ trademarks. The SVG paths are
preserved. The interface uses the brand colors for [Bluesky](https://bsky.social/about/support/branding),
[Mastodon](https://joinmastodon.org/branding), [Facebook](https://www.meta.com/brand/resources/facebookapp/logo/),
[LinkedIn](https://brand.linkedin.com/downloads), [Discord](https://discord.com/branding) and
[Telegram](https://telegram.org/press), and monochrome for
[Instagram](https://www.meta.com/brand/resources/instagram/instagram-brand/),
[Threads](https://www.meta.com/brand/resources/threads/) and
[X](https://about.x.com/en/who-we-are/brand-toolkit). The marks also work with demo media disabled. A letter badge is the fallback when a platform mark is unavailable.

## Chat place map links

The chat place card uses the Google Maps, OpenStreetMap and Apple marks from
[Simple Icons 16.0.0](https://github.com/simple-icons/simple-icons/tree/16.0.0/icons)
([CC0-1.0](https://github.com/simple-icons/simple-icons/blob/16.0.0/LICENSE.md)).
The web copies live in `frontend/src/lib/components/map-icons/`. Native copies live in
`apple/SocialHub/Resources/Assets.xcassets/map-*.imageset/`. The Apple mark identifies the
Apple Maps destination.


## Catalog space photographs

Reviewed Wikimedia Commons images are stored in the project's object store. The catalog
`space_photos` table is the per-file inventory. It records the venue, canonical source URL,
author, licence URL and required attribution. The apps show this credit and link to the original
source. Media-off mode skips the catalog photos. The operator import accepts bytes on standard
input and keeps the attribution and object reference in Postgres.

## Round two mascot studies

The ten SVG studies in [mascot-round2-art](mascot-round2-art/) and the drawings in
[the concept book](mascot-ideas-round2.pdf) are original project-authored vector paths.
The PDF embeds the project's Lexend Deca fonts and uses its Terracotta tokens.

## Refined design icons (`docs/ui/refined/icons`)

155 SVG files, frozen on 25 Dec 2026 (nine Lucide icons added on 26 Dec for the lockdown screens, `shuffle` on 1 Jan 2027 for the drawn pictures), so the design boards build unchanged. The web app ships the
Lucide ones (`frontend/src/lib/design/generated/lucide.ts`, made by `design-system/icons.mjs`); the
others are read only by the drawing scripts: `lucide/` (144, Lucide 1.96.0, ISC), `simple/` (1,
Simple Icons 16.36.0, CC0), `crosspost/` (5) and `figma/` (5), copies of the files described above.

## Refined design pictures by type

`frontend/src/lib/type-pictures.ts`: eight drawings for events, spaces and projects without a
picture. Original vector drawings made for this project's boards (`docs/ui/refined/gen3.py`),
drawn by code; no files.

`apple/SocialHub/Resources/Assets.xcassets/type-*.imageset/*.svg` (8): the same eight drawings for the Apple app,
written from that file by `apple/scripts/type-pictures.mjs`.

`frontend/src/lib/components/PlaceKindPicture.tsx`: a coloured piece of map with a Lucide icon for
places without a photo, original as well (`docs/ui/refined/g10.py`).

The Apple app draws the same Lucide set, plus the app's own `sticker`, from path strings in
`apple/SocialHubKit/Sources/SocialHubKit/Refined/LucideIcon.generated.swift`. `apple/scripts/refined-design.mjs`
writes that file from the web's generated one; no image files are added. The licence note in
`THIRD_PARTY_NOTICES.md` covers it.

## Drawn pictures for Lockdown mode

`frontend/src/lib/drawn-pictures/drawings.json`: fifty animals and things, the parts of the drawn
people and the patterns behind them (`docs/specs/drawn-pictures.md`). Original vector drawings made
for this project's boards, drawn by code in both apps; no image files.
