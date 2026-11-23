# MySocialHub UI playground

A responsive React / TypeScript / Vite UI dummy based on the MySocialHub Figma wireframes. This is separate from the Rust backend’s minimal crypto browser harness in `web/`.

The current app uses browser-local fixtures and TypeScript demo actions/persistence. The production target puts reusable headless/domain operations, authentication/storage policy, encryption/decryption, sync, reconnect and recovery in a shared Rust client core: browser WASM, native CLI/TUI and native SwiftUI/Apple clients reuse that core. React owns presentation state, accessibility, animation, navigation and thin browser APIs. This UI migration adds no production crypto, sync or WASM integration. Rendering stays in the browser with no SSR, Next.js or production Node backend; Node is build/development tooling. See the [architecture decision](../docs/specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) and [migration evidence](../docs/reports/react-migration.md).

The UI testing site is [socialhub-ui-demo.vercel.app](https://socialhub-ui-demo.vercel.app); it serves the verified React UI dummy. The current deployment and source checks are recorded in [the deployment setup](../docs/ui/vercel-setup.md). Existing hosted routes include the seven-board explorer at [/dev/artboards](https://socialhub-ui-demo.vercel.app/dev/artboards), palettes at [/palettes/index.html](https://socialhub-ui-demo.vercel.app/palettes/index.html), components at [/dev/preview](https://socialhub-ui-demo.vercel.app/dev/preview), and captioned browser recordings at [/proof/index.html](https://socialhub-ui-demo.vercel.app/proof/index.html).

```sh
pnpm install --frozen-lockfile
pnpm dev
```

Open `http://127.0.0.1:5187/#people`. Product sections share one mounted app: `#people`, `#posts`, `#events`, `#spaces`, `#chats`, `#add_contact` and `#profile`. Old path links redirect to their fragment equivalents. Development previews and the artboard explorer retain their tooling URLs. The example people, messages, schedules and actions are fictional fixtures; changes are saved only in this browser. Reset through the app menu. Photos are illustrative Unsplash images, not the identities of the example people. Maps are illustrative, without live location services.

## Add contact

People → **+** opens the add-contact flow at `#add_contact` (larger viewports: People grid on the left, panel on the right; phones: full screen with Close). The scanner opens the camera only while it shows, decodes QR codes (browser `BarcodeDetector` where it supports QR, otherwise the bundled zxing-cpp WASM decoder from `barcode-detector`, served from this origin) and recognises Instagram, WhatsApp, Signal, Telegram, SocialHub profile links and generic links. The one field searches SocialHub (fixture) people, detects pasted links, and offers round app buttons for bare usernames or numbers. A scan, link or chosen app goes straight to the form; "Swipe up / Click to enter a contact" opens an empty one.

The form keeps the wireframe order: photo of you two (camera or library), linked-platform row (unlinked apps faded with a plus; tapping one reuses the scanner and keeps the form state), name, "Where did you meet?" (location is requested only when tapped; nearby places from Overpass with a Photon fallback, Photon search while typing, OSM map preview), home cities (prefilled from an already granted location or the chosen place, Photon suggestions, removable chips), an optional home address (Photon street-level suggestions, stored with coordinates; the saved profile shows a small map and opens it in a maps app) and phone. Saving opens the saved contact beside People; contacts appear in the city grids (home city first, then met there, newest first). Contacts stay in `localStorage`, photos in IndexedDB (`socialhub-ui-demo-photos`). Place lookups use public OSM services and are prototype-only; see [the report](../docs/reports/add-contact-flow.md).

Floating controls (filter, map, plus) live in the app shell and stay mounted across tabs. The map button switches People between grid and map (only home addresses you saved or close friends shared; the title follows the zoom: "Friends around Berlin/Brandenburg/Germany/Europe/the world"), switches Posts between list and map (posts pinned at their chosen precision), and expands the Events/Spaces overview map to full screen. Events and Spaces use real OSM maps (Leaflet, lazy-loaded) that stay still until tapped. Detail screens keep the top bar with a sticky breadcrumb on phones; create flows (add contact) are full-screen with Close. Addresses and coordinates never go into URLs or logs.

## Color palettes

Use `?palette=terracotta`, `?palette=lagoon`, or `?palette=orchid`. The app menu also switches palettes and offers Light, Dark and System appearance. The choices persist across navigation and reloads; `?theme=light|dark|system` overrides the saved appearance. Button icons inherit the selected palette and appropriate inverse color on filled controls. Compact viewports (260px or narrower) automatically use a pure black Watch-style canvas, dark surfaces and adapted palette accents; photos and scannable QR codes retain their original colors. Put preferences before the fragment, for example `/?palette=lagoon&theme=dark#people`.

People and Posts use city/distance sections, with close friends and other met people together, then one final Following section. Current city and hometown remain distinct. People shuffle within each city for a browser visit; posts keep their saved order and audience filters. Settings offers 24,72,180 or480 extra sample people and a full-portrait card variation that reveals its color background on hover/focus. Saved edits survive population changes. Post photos/videos open only on explicit clicks, and videos stay paused until Play.

All buttons share drop shadows, smooth hover elevation and press feedback. The effects preserve layout and honor reduced-motion preferences.

## Components

`/dev/preview` lists components and full screens. `/dev/preview/ProfileCard?chrome=0` is a bare preview. Colocated `Component.preview.ts` files beside `Component.tsx` supply default props and named variants. Examples:

- `/dev/preview/PostCard?variant=textOnly&chrome=0&width=390&palette=lagoon`
- `/dev/preview/GatheringCard?variant=space&chrome=0`
- `/dev/preview/pages/ChatsPage?chrome=0&width=1440`

The artboard explorer at `/dev/artboards` maps screen states and component variants to actual compact (162px), phone, tablet and desktop viewports. Profile/share/event/space/chat details open in one persistent right pane on desktop while the left section narrows smoothly. Switching hash sections preserves that pane; opening another detail replaces it. Phones use a full-width detail view. Section changes slide/fade directionally, scroll edges fade only toward more content, and reduced-motion preferences are respected. Wide utility headers expose Settings and Search, and narrow containers retain More.

Supported parameters: `chrome`, `variant`, JSON `props`, `theme`, `background` (CSS color), `width` (162–2560), and `palette`. Controls are for manual development; automated proof uses `chrome=0` and URL configuration.

## Verification and proof

```sh
pnpm check
pnpm build
pnpm proof
pnpm proof:add-contact
```

`test:components`, `test:e2e` and `test:unit` run in an E2B sandbox (`scripts/e2b.sh frontend`,
`scripts/e2b.sh playwright [--shard=N/4]`, `scripts/e2b.sh motion`), not on the dev server and not in
GitHub Actions (disabled). Commit first: E2B tests the committed revision. Locally run at most one spec while debugging
(`npx playwright test tests/flows/x.spec.ts -g "case" --project=phone`). Playwright emulates
reduced motion and starts Vite with `VITE_SOCIALHUB_TEST=1`, so CSS transitions finish at once.
Tests that measure motion carry `{ tag: '@motion' }` and import `test` from `tests/motion.ts`,
which turns motion back on for them; CI runs them serially.

`test:unit` runs the platform-link parser, add-contact input/placement tests and home address/map placement tests. The add-contact camera flow mocks the camera with Chromium's fake capture device playing generated QR codes (`scripts/fake-camera.mjs`); it needs Playwright's full Chromium build (`pnpm exec playwright install chromium`) because the headless shell has no camera. Flow tests mock geolocation, Overpass, Photon and map tiles. `proof:add-contact` records captioned phone/laptop videos of the flow into `test-results/add-contact-proof/` against a running local server (it uses the real public OSM services).

The core Playwright projects use Chromium at phone 390×844 and laptop 1440×900. Responsive artboard tests also exercise 162, 390, 768 and 1512px widths. `proof` records three current interaction clips at phone 390×844, laptop 1440×900, and compact 162×613. They cover portrait reveal, sample populations, city sections, contextual panes, explicit media playback, and appearance controls. It creates MP4 and toggleable WebVTT captions, retains source recordings, and writes a source/media hash manifest. Use `PROOF_CLIPS=refinement-phone` to select a device, `PROOF_VALIDATE_ONLY=1` to check scenarios without recording, and `PROOF_RESUME=1` to append clips only when application and existing evidence hashes match. Older named scenarios remain available through an explicit `PROOF_CLIPS` selection as historical examples; they are not current acceptance proof. It requires a running local server. Its generated `/proof/index.html` gallery remains marked pending until sampled frames are reviewed separately. `test-results/verification-summary.json` records the actual test runs and any targeted reruns.

`pnpm build` writes static browser assets to `build/`; Vite copies public assets from `static/`. `pnpm preview` serves the built app locally on port 5187. Static hosting must fall back to `index.html` for nested application/tooling routes. No application server is needed.

## Vercel testing project

See `../docs/ui/vercel-setup.md`. Build locally, run `node scripts/package-vercel.mjs`, then deploy the prepared output as a preview with `vercel deploy --prebuilt --scope marcos-projects-e740a395 --yes` and push the commit. Once GitHub CI is green for that commit, promote it to the main demo with `vercel promote <preview-url> --scope marcos-projects-e740a395 --yes` (AGENTS.md "Testing and CI"). Never deploy without `--prebuilt`, enable Turbo, enable elastic machines, or upgrade build resources. The project is fixed to Basic; prebuilt uploads need no remote build. Preserve `X-Robots-Tag`, robots.txt crawling exclusion, and HTML noindex metadata in generated deployments. No analytics, backend credentials, or account data are included.

`/palettes/index.html` shows all three palettes side by side using interactive app frames. Its screen selector compares every section at the same viewport size.

The [animation evaluation](../docs/reports/ui-animation-evaluation.md) preserves historical Svelte production-build measurements and layout/paint findings. Its former framework recommendation is superseded; it does not benchmark or verify this React migration.
