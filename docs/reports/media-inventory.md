# Media inventory (before going public)

Date: 2026-11-23. Scope: every tracked image, video, font, audio and caption file
(`git ls-files` with `png jpg jpeg gif webp avif svg mp4 webm mov ttf otf woff woff2 mp3 wav ogg m4a ico icns pdf vtt`:
**731 files**), the non-media files that belong to them (`frontend/static/proof/*.html|json`),
images embedded in source as data URIs, and images or fonts loaded at runtime from packages or
remote services.

Owner rule (Marco, 23 Nov 2026): the public repo contains **no third-party or externally sourced
images or videos** (stock/platform photos, Creative Commons or other licensed media) and **no
AI-generated images**. Anything whose origin is unknown is treated as "UNKNOWN — remove before public".

Classes: `original-by-Marco`, `generated-by-project-code`, `project-proof-capture`,
`third-party/licensed`, `unknown`. Actions: `keep`, `remove before public`, `DECISION NEEDED`.

## Summary

| Class | Files | Action |
| --- | ---: | --- |
| original-by-Marco (Figma placeholders and shapes, web + Apple copies) | 154 | keep |
| generated-by-project-code: AppIcon placeholder | 11 | keep (replace with Marco's icon; generator not tracked) |
| generated-by-project-code, AI-authored: stickers (web + Apple) | 36 | remove before public |
| project-proof-capture: `frontend/static/proof` (frames, mp4, vtt) | 312 | remove before public (they show the Unsplash photos) |
| third-party/licensed: Unsplash photos (web + Apple) | 34 | remove before public |
| third-party/licensed: post video derived from an Unsplash photo (web + Apple) | 2 | remove before public |
| third-party/licensed: open-source icon-set glyphs via Figma (web + Apple) | 164 | DECISION NEEDED |
| third-party/licensed: platform logos (phone, Signal, Instagram) via Figma (web + Apple) | 6 | DECISION NEEDED |
| third-party/licensed: Lexend Deca TTF (SIL OFL 1.1, `OFL.txt` tracked) | 4 | keep |
| unknown: unnamed icon glyphs via Figma (web + Apple) | 8 | UNKNOWN — remove before public (DECISION NEEDED: they are used) |
| **Total** | **731** | 384 remove, 178 decision needed, 169 keep |

Plus 5 non-media proof files (`frontend/static/proof/index.html`, `manifest.json`, `review.json`,
`review-react-migration.json`, `filter-navigation-review.json`) that go with the proof captures.

The Apple asset catalog holds **byte copies** of the web files, written by
`frontend/scripts/export-apple-fixtures.mjs` (`Assets.xcassets/{Photos,Stickers,Figma}`,
`Resources/Media`; "Do not edit by hand"). Apple copies share the origin of their web source;
name mapping `/images/marco.jpg → photo-marco`, `/stickers/hello/wave.svg → sticker-hello-wave`,
`/figma/x.svg → figma-x` (`apple/SocialHubKit/Sources/SocialHubKit/Models.swift:326`).

## 1. Photos and video

| Path(s) | Count | Kind | Where used | Origin + evidence | Class | Action |
| --- | ---: | --- | --- | --- | --- | --- |
| `frontend/static/images/{alex,amina,christopher,ellie,jonas,lena,marco,noah,sofia}.jpg` | 9 | JPEG portraits 480×720 (alex 480×320, lena 480×600) | `src/lib/fixtures.ts` (people `avatar`, `me`), `src/lib/population.ts:5,18` (480 generated people reuse them), all avatar `<img>`s; tests: `tests/components/profile-feed.spec.ts:17` (`/images/marco.jpg`), `tests/flows/contact-photo.spec.ts:53` (reads `static/images/lena.jpg` as the upload); Apple: `ContactFormView.swift:156` (`photo-lena` as test photo), `SocialHubKitTests.swift:51` | "Illustrative photographs from Unsplash" (`docs/ui/implementation-brief.md:36`), "Photos are illustrative Unsplash images" (`frontend/README.md:14`); added in `0c6946d` (initial import, 2026-11-14). No per-photo credits or provenance manifest exists in the repo. | third-party/licensed | remove before public |
| `frontend/static/images/{art,city,craft,cycling,dinner,garden,makerspace,workshop}.jpg` | 8 | JPEG scenes 1200×800 | `fixtures.ts` (covers, post `image`, events, spaces, projects), `population.ts:6`, `pages/PostsPage.tsx:174` (`/images/art.jpg` as video poster in the composer), `tests/components/gathering-labels.spec.ts:6` (`/images/craft.jpg`) | same as above | third-party/licensed | remove before public |
| `apple/SocialHub/Resources/Assets.xcassets/Photos/photo-*.imageset/*.jpg` | 17 | copies of the 17 JPEGs | `DemoFixtures.swift` via `AssetName.forWebPath`, Apple UI tests | export script, commit `84008b9` | third-party/licensed | remove before public |
| `frontend/static/media/studio-moment.mp4` | 1 | H.264 540×720, 8 s, AAC tone | post `studio-motion` in `fixtures.ts:17`; `PostCard.preview.ts:4`, `PostMediaViewer.preview.ts:4`; `tests/flows/media-artboards.spec.ts`, `tests/components/appearance.spec.ts:63` | "motion study made locally from the existing art photograph, with a quiet generated tone" (`docs/ui/artboard-coverage.md:33`); `0c6946d` | third-party/licensed (derivative of Unsplash `art.jpg`) | remove before public |
| `apple/SocialHub/Resources/Media/studio-moment.mp4` | 1 | copy | Apple post video | export script, `84008b9` | third-party/licensed | remove before public |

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
| `apple/SocialHub/Resources/Fonts/LexendDeca-{Regular,Medium,SemiBold,Bold}.ttf` | 4 | TrueType | `apple/project.yml:53` `UIAppFonts` | Lexend Deca, The Lexend Project Authors (Google Fonts); `84008b9` | third-party/licensed, **SIL OFL 1.1**; `apple/SocialHub/Resources/Fonts/OFL.txt` is tracked alongside | keep |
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

No other `data:image` occurrences in `frontend/src`, `frontend/scripts`, `frontend/tests`,
`apple/`, `web/`, `crates/`, `tests/`, `infra/` or `scripts/`.

## 7. Runtime images from packages and remote services (not tracked)

| Source | Where | Licence / terms | Note |
| --- | --- | --- | --- |
| OpenStreetMap tiles `https://tile.openstreetmap.org/{z}/{x}/{y}.png` (`src/lib/places.ts:17`) | `CommunityLeaflet.tsx`, `PlaceMap.tsx`, `PeopleMap.tsx`; tests mock them (`tests/components/add-contact-previews.spec.ts:28`) | © OpenStreetMap contributors, ODbL; tile usage policy; attribution shown in the map | third-party, loaded at runtime, not in the repo. Allowed native difference: Apple uses MapKit. Not affected by media-off mode. |
| `simple-icons@16.36.0` WhatsApp and Telegram glyphs (`components/PlatformIcon.tsx:1`) | contact links | CC0 (icons); the logos are trademarks of their owners | inline SVG paths from npm, not tracked |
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
