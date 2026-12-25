# City sections, population controls and motion

> **Older design record.** [The refined design](refined/README.md) (25 Dec 2026) is binding for web and
> Apple and wins wherever this page says something else. Keep this page only as history.

> Historical evidence: Svelte/SvelteKit descriptions and measurements below refer to the previous frontend. The [2026-10-24 architecture](../specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) supersedes that framework selection with static React/TypeScript/Vite. Prior passing checks do not verify the React migration; see [current migration evidence](../reports/react-migration.md).

People and Posts now group met people by shared current city, nearest first,
with one final Following section. Relationship and audience filters remain
available. Followed hometowns do not imply shared current presence. People keep
a shuffled city order for the visit; post order stays fixed within each city.

Settings offers 24, 72, 180 or 480 additional fictional people and a choice of
background cards or full-portrait cards. In the portrait variation, hover and
keyboard focus shrink the image into the original bottom-left silhouette and
reveal the color background. Touch opens profiles directly. Preferences survive
reload; saved contacts, edits, posts and relationships are preserved. Generated
profiles have stable identities, working profiles/chat/follow interactions, and
only edited inspected examples enter saved data.

Post media no longer opens automatically while scrolling, including browsers
with the old media-focus setting enabled. Fullscreen opening and video playback
require separate explicit actions. Videos open paused and retain mute choices.
The old automatic-focus setting was removed.

Panes use 260ms fast-start/slow-finish motion, sections 180ms, dialogs 140ms, and
card reveals 240ms. Reduced motion remains supported. The detail pane reveals
at its final geometry; visible left-side items move with transforms after one
layout update. Scroll fades cache stable appearance/geometry and update only
changed values. Offscreen people cards retain square geometry while deferring
their rendering. Compact settings has an explicit Close button and Escape.

The [performance evaluation](../reports/ui-animation-evaluation.md) records the
production-build measurements and the recommendation to retain Svelte for the
browser UI. Rust remains the backend/shared-client target and SwiftUI the Apple
UI target. The [validation record](../reports/ui-city-motion-validation.json)
identifies the frozen source and the final tests and deployment checks.

The frozen candidate passed the full component suite (156 passed, 18 intentional
viewport skips), full interaction suite (69 passed, 19 intentional viewport
skips), and Svelte checking with no errors or warnings. The performance report
records a local desktop profile-opening p95 of 33.4 ms versus 50 ms before these
changes. Desktop motion still misses a consistent 60 Hz frame budget; the
measurements demonstrate reduced rendering cost, not universal smoothness.

Real browser proof passed frame and caption review: phone 390×844 (22.84s),
laptop 1440×900 (23.04s), and compact 162×613 (15.64s). The compact recording
validates the web preview; it does not substitute for native watchOS testing.
The [recording gallery](https://socialhub-ui-demo.vercel.app/proof/index.html)
provides all three MP4 files with toggleable WebVTT captions. Source recordings,
reviewed PNG frames and source/media hashes remain in the frontend proof data.
