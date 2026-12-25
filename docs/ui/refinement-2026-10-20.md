# UI refinement — 2026-10-20

> **Older design record.** [The refined design](refined/README.md) (25 Dec 2026) is binding for web and
> Apple and wins wherever this page says something else. Keep this page only as history.

> Historical evidence: Svelte/SvelteKit descriptions and measurements below refer to the previous frontend. The [2026-10-24 architecture](../specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) supersedes that framework selection with static React/TypeScript/Vite. Prior passing checks do not verify the React migration; see [current migration evidence](../reports/react-migration.md).

The later [city/population/motion revision](city-population-and-motion-2026-10-20.md)
supersedes the relationship-circle grouping described in this earlier release.

The product demo is one browser-rendered app at `/`, with section fragments `#people`, `#posts`, `#events`, `#spaces` and `#chats`. Existing path bookmarks redirect to the corresponding fragment. Preview and artboard tools keep their development URLs.

Desktop details share one persistent, nonmodal right pane. Sharing, a profile, an event, a space or a conversation can replace its content. Section navigation changes the left side while preserving the selected pane and its state. The pane expands while the left content/header/navigation narrow, using fast-start, slow-finish easing. Narrow viewports show full-width details. Reduced motion removes spatial animation.

People covers and shading are grayscale at rest; avatars retain their color. Hover and keyboard focus reveal the background color, while moving away after a mouse click restores grayscale. Cards omit city labels and support arbitrary chosen names. Additional sample posts and circle profiles merge into existing saved demo data without replacing user posts, edits, relationships, reactions, comments or profile data.

Event/space date, time, distance and rating metadata uses 16px text. Chat preview copy uses 16px in normal layouts, with smaller compact text where needed. Heading hierarchy and the wireframe dimensions remain intact. The share control aligns with the profile avatar.

Scroll-aware top/bottom fades indicate remaining content. They follow the actual viewport or pane edges, adapt as panels resize, and cannot intercept controls. The main header becomes transparent while scrolling so it does not introduce a second clipping boundary. Chat logs have independent fades without covering the composer.

Watch-sized web previews automatically use a pure black canvas, dark surfaces and adapted palette accents at widths up to 260px. Photos and QR quiet zones stay unchanged. This is a compact browser preview, not a native watchOS implementation.

People and Posts share the following circle order:

1. Close friends currently in the user's city (Berlin in the examples).
2. People the user has met, currently in that city.
3. Close friends in other nearby cities, one section per city, nearest first.
4. People the user has met in other nearby cities, one section per city, nearest first.
5. Followed people from Berlin.
6. Followed people from Germany.
7. Followed people from each other country.

The first four tiers use explicitly shared current-city information. The following tiers use hometown/country information and never imply shared current presence. People shuffle within a circle and keep that order for the browser visit, including reloads; posts retain their saved order within each circle. Circle and audience filters narrow the feed. Each entry appears in its closest matching circle, as confirmed by the user. Unconnected profiles remain accessible through Discover and origin search; current-city search requires a connection. Feed and profile post lists enforce the same private-post visibility, and public profile views show only public posts.

The existing settings menu offers Light, Dark and System appearance. The URL accepts `theme=light|dark|system`; preferences persist and System follows live operating-system changes. All three palettes have distinct dark surfaces and readable accent/inverse tokens. Monochrome button artwork uses the original SVG geometry with palette-aware paint; photos, contact logos and QR quiet zones retain their original pixels. Compact previews remain black in every appearance.

Execution evidence is recorded under `frontend/test-results/`; reviewed recordings and matching WebVTT captions are published through the proof gallery after source verification. Saved Figma references were used as authorized after the integration quota was reached; this is not a fresh exact-pixel-fidelity claim.

Final verification passed: 140 component checks and 64 complete-app journey checks,
with 18 intentional viewport skips in each suite. The final privacy refinements
also passed 14 focused component checks and two phone/desktop journeys. Svelte
check reported zero errors/warnings and the static build passed. Three actual
browser recordings (phone 26.76s, laptop 26.92s, compact 17.96s) have matching
WebVTT captions and 12 reviewed lossless PNG frames each. Source/video/caption
hashes were checked. JPEG frame-preview display artifacts were isolated through
unchanged PNG roundtrips and did not require product changes.

The [updated testing site](https://socialhub-ui-demo.vercel.app/?palette=terracotta#people)
and [captioned recordings](https://socialhub-ui-demo.vercel.app/proof/index.html)
are deployed. All seven screens passed the deployed compact/phone/tablet/desktop
check with no browser errors. This used prebuilt static uploads, zero remote
builds and Basic/fixed Vercel settings. See
[the validation record](../reports/ui-refinement-validation.json) and
[the separate Rust migration evidence](../reports/rust-migration.md). The UI
continues to use browser-local data; full Rust-core web/Swift bindings and native
Watch validation remain separate.
