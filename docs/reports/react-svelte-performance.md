# React versus Svelte: deployed build comparison

Measured 2026-10-25. Recommendation: **keep React, TypeScript and Vite**. The current implementation has larger uncompressed JavaScript, but its compressed initial code download is slightly smaller and it reaches first visible content sooner than the previous deployed SvelteKit implementation in this controlled comparison. These measurements do not justify a rollback. Optimize image delivery before reconsidering the UI framework.

## What was compared

| Build | Deployment | Role |
| --- | --- | --- |
| Svelte/SvelteKit, 2026-10-20 | `dpl_6utVzUZBGpi7ZU1i47vEYzaTMaTS` | Last deployed Svelte implementation |
| React/Vite migration, 2026-10-24 | `dpl_FLMUVfm7fBsW14FJ1FJYkpq4k6Eu` | Artifact-size reference before subsequent UI changes |
| Current React/Vite, 2026-10-24 | `dpl_4x5VmVQYKAi17sPj2dZWZ2cw3XXt` | Current production alias, including later filter/navigation work |

The current public site is [socialhub-ui-demo.vercel.app](https://socialhub-ui-demo.vercel.app). Its entry HTML, initial JavaScript/CSS and proof manifest were checked against the selected deployment's file hashes. Production was unchanged by this investigation.

Old immutable deployment hostnames now redirect to Vercel authentication. To avoid measuring a login page or changing project protection, the exact static artifacts were recovered through Vercel's authenticated read API. Every recovered file was checked against its deployment file UID using SHA-1. Existing local files were reused only when their content hash matched. No old source was rebuilt, and no dependency versions were substituted.

Comparative browser timings therefore measure **deployed artifacts under identical local hosting**, rather than claiming a direct live-CDN race between the two deployment URLs. The public React site was measured separately as a sanity check.

## File size

Binary units are used: KiB = 1,024 bytes; MiB = 1,048,576 bytes.

| Complete static artifact inventory | Old Svelte | Original React migration | Current React |
| --- | ---: | ---: | ---: |
| All JavaScript, uncompressed | 316.1 KiB | 447.4 KiB | 450.0 KiB |
| All CSS, uncompressed | 133.1 KiB | 142.3 KiB | 145.9 KiB |
| All JavaScript + CSS, uncompressed | 449.2 KiB | 589.6 KiB | 595.9 KiB |
| All JavaScript + CSS, gzip level 9, summed per file | 162.0 KiB | 152.7 KiB | 155.0 KiB |
| All JavaScript + CSS, Brotli quality 5, summed per file | 151.2 KiB | 143.2 KiB | 145.5 KiB |
| Complete deployed artifact | 34.13 MiB | 33.88 MiB | 45.44 MiB |
| Review videos/screenshots and other `/proof/` evidence | 31.14 MiB | 30.76 MiB | 42.32 MiB |
| Everything outside `/proof/` | 2.98 MiB | 3.12 MiB | 3.13 MiB |

The full code inventory includes developer preview routes and font stylesheets; it is not the initial download or an isolated measurement of framework runtime. The full artifact includes files ordinary visitors never request. The current deployment's extra 11.31 MiB is almost entirely extra proof evidence: `/proof/` increased by 11.17 MiB. Comparing CLI upload logs would also be misleading because uploads can reuse files already present on Vercel.

For opening the People screen with the same fixture population, palette, theme and order:

| Initial cold-load resources, normalized local HTTP/2/Brotli hosting | Old Svelte | Current React |
| --- | ---: | ---: |
| JavaScript before compression | 278.4 KiB | 417.0 KiB |
| JavaScript + CSS downloaded body | 134.8 KiB | 131.8 KiB |
| JavaScript network requests | 44 | 2 |
| CSS network requests | 28 | 1 |
| Total downloaded body, phone viewport, including images/fonts | 1.125 MiB | 1.122 MiB |

React's initial uncompressed JavaScript is approximately 50% larger, which remains relevant to parsing and memory. However, the code downloaded under identical compression is about 2% smaller after including CSS. Images and fonts dominate the complete first-screen download; both versions use the same first six people and image assets. The current React packaging also has substantially fewer startup code requests. These are properties of these builds, not guarantees about every React or Svelte app.

## Loading measurements

Chromium `156.0.8078.4`, seven samples per application/profile/cache state: 56 comparative navigations. The candidates alternate order between iterations. Each cold sample starts in a fresh browser context with cache cleared. Warm samples navigate with warmed asset caches using a different benign query value, not a literal same-URL reload. Each local server uses identical cache headers, HTTP/2 over HTTPS, and Brotli quality 5 for text assets. This controlled warm-cache setup differs from Vercel's current `max-age=0,must-revalidate` headers.

The simulated phone uses a `390x844` viewport, 4x CPU slowdown, 1.6 Mbps download, 750 Kbps upload and 150 ms latency. This is desktop Chromium throttling with DPR 1, not a physical phone or field measurement. Laptop uses `1440x900` without CPU/network throttling. Browser recording and tracing are disabled during measurement. Both apps render 89 cards with a fixed visit seed and 72 generated people; the first six card names and ordering match. Screenshots of both completed layouts were reviewed.

| Timing, median with full observed range | Old Svelte | Current React |
| --- | ---: | ---: |
| Phone cold: first contentful paint | 2.320 s (2.300–2.352) | 1.744 s (1.716–2.036) |
| Phone cold: largest contentful paint | 6.160 s (6.128–6.172) | 5.616 s (5.596–5.880) |
| Phone cold: images in first six cards loaded | 7.587 s (7.555–7.593) | 7.038 s (7.025–7.307) |
| Phone warm asset cache: first contentful paint | 1.036 s (1.008–1.116) | 0.672 s (0.644–0.752) |
| Laptop cold: first contentful paint | 0.368 s (0.352–0.396) | 0.284 s (0.256–0.300) |
| Laptop cold: largest contentful paint | 0.424 s (0.408–0.444) | 0.392 s (0.376–0.408) |

React's median cold phone first paint is 0.576 s sooner, roughly 25%. Its median largest paint is 0.544 s sooner. The desktop difference is small in absolute terms. Both mobile loads still spend several seconds waiting for card images. First-six-image completion is an asset-loading observation, not image decoding, time to interactive or a Core Web Vitals metric. The raw data's DOM/layout-ready mark similarly does not establish interactivity; excess long-task time is not labelled standard TBT.

Five additional cold/warm pairs were measured against the current public React alias with the same simulated phone conditions:

| Public React site | Median | Range |
| --- | ---: | ---: |
| Cold first contentful paint | 1.868 s | 1.824–1.900 s |
| Cold largest contentful paint | 5.732 s | 5.708–5.760 s |
| Warm first contentful paint | 0.804 s | 0.800–0.868 s |
| Cold JavaScript + CSS downloaded body | 145.3 KiB | Same across samples |

The public site's compression/cache behavior and real connection overhead differ from the normalized local servers, so these live values should not replace one side of the comparative table. All final samples completed without page errors, failed requests or unsuccessful HTTP responses. An initial HTTP/1.1 experiment and a pilot that stopped before lazy card images loaded were retained as exploratory evidence and excluded from the final result. The final comparison uses HTTP/2 and waits for the first six cards' images, network idle and fonts before collecting the final paint observations.

## Architecture recommendation

Keep React. The measured current application loads sooner than the previous Svelte implementation without a meaningful increase in compressed first-screen download. Svelte's smaller uncompressed JavaScript is a real advantage, but it did not produce a loading advantage here. A leaner Svelte/Vite implementation could perform differently; this investigation compares the actual historical SvelteKit build and the current React/Vite build, including their implementation and feature differences.

React also retains the strongest concrete benefit in the earlier decision: reuse of the application's presentation components in Remotion. [Remotion's model](https://www.remotion.dev/docs/idea) explicitly uses React components driven by frame numbers. Reuse still requires [deterministic animation wrappers](https://www.remotion.dev/docs/flickering), controlled fixtures/assets and props-driven views; ordinary app timers or interactive state cannot simply be assumed deterministic. Keep video tooling outside the product app bundle.

[HyperFrames](https://hyperframes.heygen.com/guides/hyperframes-vs-remotion) offers an HTML/CSS/JavaScript route to deterministic videos, but its official documentation did not establish direct supported Svelte component imports equivalent to Remotion's React composition model. Svelte custom elements may provide an integration route, but that remains a separate proof to validate. This research did not establish that coding agents are inherently better at React: [Svelte maintains official agent tools](https://svelte.dev/docs/ai/overview), so training-data assumptions should not decide the stack.

The future shared Rust client core fits either framework. Synchronization, encryption/decryption, storage/authentication policy and recovery remain Rust concerns shared through WASM and native bindings. The measured app is still a fixture-only UI dummy and includes no future production WASM payload. Neither a Rust architecture advantage nor an unmeasured agent-quality advantage is used to justify React.

The next performance work should target resized/compressed card images, critical-image loading, and suitable cache headers for hashed static assets. Reassess the framework if an agreed production performance budget is missed after those improvements. No rollback, application-source change, architecture-instruction change, project-setting change or new deployment was made in this investigation.

## Reproduction and evidence

Run from `frontend/` with existing Vercel CLI authentication and installed Playwright Chromium. Capture uses read-only API requests and confirms the selected current production ID before recovery:

```bash
node scripts/capture-framework-builds.mjs
BENCH_HTTP2=1 node scripts/framework-load-benchmark.mjs
BENCH_HTTP2=1 BENCH_LIVE=1 BENCH_LABELS=react-current BENCH_PROFILE=phone-4g BENCH_REPEATS=5 BENCH_RUN=live-react node scripts/framework-load-benchmark.mjs
node scripts/summarize-framework-benchmark.mjs
```

- [Summary with medians/ranges and inventories](../../frontend/test-results/framework-benchmark/summary.json)
- [Comparative raw observations](../../frontend/test-results/framework-benchmark/comparison.json)
- [Public React raw observations](../../frontend/test-results/framework-benchmark/live-react.json)
- [Captured build identities and file hashes](../../frontend/test-results/framework-benchmark/builds.json)
- [Public alias identity check](../../frontend/test-results/framework-benchmark/live-identity.json)
- [Svelte phone screenshot](../../frontend/test-results/framework-benchmark/comparison-svelte-phone-4g.png), [React phone screenshot](../../frontend/test-results/framework-benchmark/comparison-react-current-phone-4g.png)

Vercel's [file retrieval API](https://vercel.com/docs/rest-api/deployments/get-deployment-file-contents) documents authenticated recovery of the deployed files. Local snapshots and generated browser results remain verification artifacts; the report and scripts preserve the method without publishing any credentials.
