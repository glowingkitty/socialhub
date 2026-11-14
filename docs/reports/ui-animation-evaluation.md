# UI animation evaluation — 2026-10-20

> Historical evidence: Svelte/SvelteKit descriptions and measurements below refer to the previous frontend. The [2026-10-24 architecture](../specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) supersedes that framework selection with static React/TypeScript/Vite. Prior passing checks do not verify the React migration; see [current migration evidence](react-migration.md).

Keep Svelte for the browser UI and fix the rendering work before considering a Rust/WASM UI rewrite. The production-build baseline shows repeated desktop layout and paint during pane transitions; it does not establish a computation bottleneck that WASM would remove. This is a recommendation from the measurements and source inspection below, not a benchmark of competing frameworks.

## Baseline measurements

Run began **2026-10-20 13:48:15 CEST (Europe/Berlin, UTC+02:00)**, using Chromium **156.0.8078.4**, local production static build SHA-256 `38b019d056515fb3aed833c42d84a13ca05b9947e41c024be4b5a393efc15571`. The script serves `frontend/build` on an ephemeral loopback port with SPA fallback; it adds no dependencies and does not rebuild the application.

Reproduce after `pnpm --dir frontend build`:

```sh
node frontend/scripts/animation-benchmark.mjs improved
```

Raw baseline: `frontend/test-results/animation-benchmark/baseline.json`. Script: `frontend/scripts/animation-benchmark.mjs`. Each profile/share operation has three repeats at phone 390×844 and laptop 1440×900. Section navigation and scroll below use two valid baseline repeats: initial script iteration 2 selected the already active People section; that iteration's section-switch and following scroll are excluded. The script now always selects Posts, so future repetitions are valid.

Values are **medians of per-run measurements**. Layout count/time and style time come from CDP Performance metric deltas; paint comes from summed trace Paint events. Per-run rAF p95 is calculated across action plus 900 ms settling window; the scroll action itself lasts about 550 ms before that settling window. This is not an animation-only frame distribution.

| Viewport | Operation | rAF p95, ms | Layouts | Layout, ms | Style, ms | Paint, ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Phone | Profile open | 16.8 | 3 | 7.6 | 16.6 | 12.7 |
| Phone | Profile close | 16.7 | 2 | 0.3 | 14.7 | 5.1 |
| Phone | Share open | 16.8 | 4 | 1.8 | 14.8 | 7.5 |
| Phone | Share close | 16.8 | 2 | 0.4 | 11.8 | 3.6 |
| Phone | People → Posts | 25.1 | 5 | 16.9 | 27.0 | 29.5 |
| Phone | Scroll Posts | 16.8 | 2 | 3.3 | 20.8 | 8.2 |
| Laptop | Profile open | 50.0 | 53 | 66.9 | 22.5 | 52.7 |
| Laptop | Profile close | 33.4 | 57 | 31.1 | 19.4 | 73.6 |
| Laptop | Share open | 33.3 | 92 | 62.3 | 25.8 | 85.9 |
| Laptop | Share close | 33.4 | 76 | 30.7 | 21.2 | 104.0 |
| Laptop | People → Posts | 33.4 | 5 | 13.5 | 20.4 | 30.9 |
| Laptop | Scroll Posts | 16.8 | 2 | 2.0 | 17.7 | 6.9 |

Phone profile/share mounting and section navigation occasionally produced 52–66 ms long tasks; laptop section navigation had one 58 ms long task. Desktop pane transitions stuttered even without >50 ms long tasks: work can miss a 16.7 ms frame budget without crossing the long-task threshold. The baseline establishes local desktop pane churn and occasional navigation stalls. It does not prove the exact share of time caused by Svelte, QR generation, images, filters, or individual scroll action instances.

No video or screenshots were captured during metrics. Tracing still adds overhead. Headless Chromium on this host, unthrottled CPU, localhost assets, and a phone-sized viewport do **not** reproduce the user's phone/GPU or Safari. rAF intervals indicate scheduling gaps, not compositor presentation/drop counts. CDP counters and trace events differ in their accounting and measurement boundaries; do not add their totals together. Warm/cold mounting, initial image decode, and concurrent host work can affect the three short runs. Verify perceived improvement separately with actual interaction video and on representative devices.

## Source findings and bounded changes

The inspected baseline `frontend/src/lib/motion.ts` generates a desktop pane `width` tween lasting 560 ms; mobile already uses transform/opacity. `AppShell.svelte` simultaneously transitions header/stage `width` and navigation/FAB `left`/`right`. These properties change layout while list grids and pane content wrap. This matches the measured 53–92 desktop layouts per pane interaction versus 2–4 on phone. Set final layout geometry once and animate transform/opacity for the pane and movable controls; use a measured FLIP transform or a brief content transition if the underlying list needs visible movement. Preserve final 430 px list/pane geometry and existing structure. Google’s browser rendering guidance explains why geometry animations require layout/paint and why transform/opacity can be compositor optimized. [Animations and performance](https://web.dev/articles/animations-and-performance).

The baseline `scrollEdges.ts` reads bounds and scroll extents, writes dataset attributes, then reads computed styles from the node and ancestors, and writes all edge styles on every scheduled render. ResizeObserver can repeatedly schedule this during width animation. Batch reads before writes, cache palette/shape values until relevant invalidations, update only changed values, and keep scroll-only updates to visibility where geometry is stable. This is a source-derived optimization opportunity; the benchmark does not independently isolate its cost. [Avoid layout thrashing](https://web.dev/articles/avoid-large-complex-layouts-and-layout-thrashing).

Blurred sticky headers, broad button `filter: drop-shadow(...)` transitions, and large shadows are additional paint candidates. Do not delete visual effects based only on inspection; profile paint/raster work on target hardware after removing the repeated layout. Section content already uses transform/opacity, so navigation stalls require separate attribution to mounting, layout, image decode, or other tasks before a broader rewrite.

## Rust/WASM and platform choices

| Option | Likely effect on this finding | Recommendation |
| --- | --- | --- |
| Svelte DOM UI with targeted motion changes | Directly reduces repeated browser layout and paint while preserving semantic controls and existing UI | First choice; compare the same production benchmark after changes |
| Rust/WASM DOM framework | Changes application/runtime code; browser still lays out and paints the DOM; WASM reaches Web APIs through imports/glue | No demonstrated advantage for this bottleneck; do not rewrite for animation alone |
| Rust/WASM compute module or worker | Can help independently measured compute-heavy work such as indexing, crypto, or processing | Retain Rust shared-core direction and apply where profiling supports it; no forced UI migration |
| Canvas/WebGPU UI | Changes rendering model and can avoid DOM layout for drawn content; adds text, input, selection, focus, scrolling, and accessibility implementation work | Consider for a specialized dense visualization, not the entire social/forms/navigation UI |
| Native SwiftUI Apple clients | Separate native rendering target; web Chromium results do not predict native performance | Keep the selected Apple architecture; validate independently on device |

Svelte compiles components into browser code, so replacing it does not automatically remove a heavy virtual-DOM reconciliation layer: that is not Svelte's basic model. [Svelte overview](https://svelte.dev/docs/svelte/overview). WASM is a computation format, not an alternate browser layout engine; direct DOM access still requires the host API boundary. [MDN WebAssembly concepts](https://developer.mozilla.org/en-US/docs/WebAssembly/Guides/Concepts). The expected lack of benefit from a DOM rewrite here is an inference from those platform facts and this application's measured layout/paint behavior; no Rust UI implementation was built or measured.

WebGPU exposes GPU compute/rendering, rather than supplying a ready-made accessible application UI. [MDN WebGPU](https://developer.mozilla.org/en-US/docs/Web/API/WebGPU_API). Canvas drawing lacks the semantic information exposed by HTML; an accessible whole-app canvas requires compensating structures and behavior. [MDN canvas accessibility](https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/canvas#accessibility). That cost makes a whole-app renderer rewrite disproportionate to the bounded transition issue observed here.

## Follow-up comparison

The improved implementation changes the tested workload as well as animation/rendering: baseline People had 20 profiles; the improved default adds 72 generated profiles, and grouping combines cities into five groups plus Following. Profile images now load lazily, grayscale changes crossfade, and square card wrappers use `content-visibility:auto` while preserving their aspect ratio. These measurements therefore compare the resulting application versions, not an isolated single-variable animation experiment. Offscreen skipping and lazy media mitigate the increased content; apparent gains cannot be attributed exclusively to motion changes.

The desktop pane now reveals with clip-path/opacity at its fixed final geometry over 260 ms. The main content/header width still narrows over 260 ms, so some per-frame layout remains. Sections use 180 ms, dialogs 140 ms, and card transitions 240 ms. The scroll-edge action caches style/geometry, batches reads before writes, and updates only changed values. Automatic media focus/autoplay observers were removed in favor of manual behavior. Clip-path avoids pane reflow but is not guaranteed to be compositor-only on every target; assess the trace and actual device behavior.

The first improved run began **2026-10-20 13:58:14 CEST (Europe/Berlin, UTC+02:00)**, same Chromium, production build SHA-256 `ff28a0a787098f09b74ed18d6759cc8520083bb22838791d9488d25e8f7cdb02`. Raw data: `frontend/test-results/animation-benchmark/improved.json`. The table uses all three pane repeats; section/scroll use only iterations 1 and 3 in both versions for matching the valid baseline. Concurrent development verification may contribute host contention; the benchmark itself recorded no video.

| Viewport | Operation | rAF p95 baseline → improved, ms | Layout time baseline → improved, ms | Paint baseline → improved, ms |
| --- | --- | ---: | ---: | ---: |
| Phone | Profile open | 16.8 → 16.8 | 7.6 → 44.4 | 12.7 → 17.7 |
| Phone | Profile close | 16.7 → 16.8 | 0.3 → 0.4 | 5.1 → 8.0 |
| Phone | Share open | 16.8 → 16.8 | 1.8 → 21.5 | 7.5 → 8.9 |
| Phone | Share close | 16.8 → 16.8 | 0.4 → 4.1 | 3.6 → 6.1 |
| Phone | People → Posts | 25.1 → 16.8 | 16.9 → 19.7 | 29.5 → 36.1 |
| Phone | Scroll Posts | 16.8 → 16.7 | 3.3 → 0.0 | 8.2 → 1.9 |
| Laptop | Profile open | 50.0 → 66.6 | 66.9 → 100.9 | 52.7 → 25.2 |
| Laptop | Profile close | 33.4 → 33.4 | 31.1 → 28.8 | 73.6 → 23.4 |
| Laptop | Share open | 33.3 → 33.4 | 62.3 → 78.0 | 85.9 → 26.7 |
| Laptop | Share close | 33.4 → 33.4 | 30.7 → 50.4 | 104.0 → 23.3 |
| Laptop | People → Posts | 33.4 → 33.4 | 13.5 → 14.8 | 30.9 → 24.0 |
| Laptop | Scroll Posts | 16.8 → 16.8 | 2.0 → 0.0 | 6.9 → 2.3 |

This first pass substantially reduced desktop pane paint (roughly 52–78% across these operations) and scroll style work (phone 20.8 → 1.3 ms; laptop 17.7 → 1.5 ms). It did **not** improve desktop pane frame cadence: profile opening worsened and other desktop pane p95 values stayed around 33 ms. Shorter durations can feel quicker while still missing frames. The larger profile population means this is not proof that a particular change increased layout cost, but it rules out claiming a smooth desktop result from this run. The remaining list/header width transition should be removed or replaced with a bounded transform/content animation and remeasured before accepting the animation performance work.

### Final bounded layout fix

The final implementation removes width/left/right/margin transitions from the shell, navigation controls, and standalone People list. The final 430 px main column (382 px inner standalone list) takes effect once. `layout-motion.ts` captures a maximum of 24 visible stable cards, headings, and controls before the DOM update, measures their final bounds after Svelte's update, then uses individual translate/scale animations for 260 ms with fast-start easing. Only People cards scale; headings, event cards, chat items, post entries, and controls translate. The entire main stage and its text are never stretched as one layer. The helper preserves existing transforms such as navigation centering, handles interrupted motion, and skips phone/reduced-motion changes. The pane retains its fixed-geometry clip-path/opacity reveal. Card wrappers reserve 16 px of paint overflow for drop shadows while retaining offscreen content skipping.

Focused bare-preview checks passed: **9 passed, 1 intentional phone-only skip**, covering visible card interpolation, fast-start motion ending within 330 ms, fixed final layout width throughout that interpolation, panel close/reopen, own-profile controls, reduced motion, independent pane scroll fades, and controls remaining interactive. `pnpm --dir frontend check` passed with zero errors/warnings; production build passed. Laptop share and phone own-profile screenshots were inspected; the implementation owner owns final interaction video and broader flows.

Verification initially exposed stale CSS from the long-lived Vite server (computed width transition persisted despite its removal from source). Restarting Vite resolved it. Another failed assertion used Marco, whose randomized larger circle order could put him offscreen; the visible-only helper correctly omitted that card. The spec now samples the first visible stable card and still requires multiple intermediate visual frames and fixed layout geometry. The production benchmark also resets scroll to zero and settles before each iteration, then chooses the first visible card and settles again before timing. Baseline Marco was visible; this correction keeps the measured task a visible profile opening rather than measuring Playwright scrolling thousands of pixels. The first improved run's named-target profile measurements may include that incidental scrolling; target profile content can also differ, so profile figures are not a controlled single-variable comparison.

Final run began **2026-10-20 14:07:44 CEST (Europe/Berlin, UTC+02:00)**, same Chromium, build SHA-256 `e3a78d169543a8e9f48227e5b96414dea9fc8e839406c6b956d7bc7516cc8a8b`. Raw data: `frontend/test-results/animation-benchmark/final.json`. Other project browser runs were idle during this final benchmark. As above, pane medians use three repeats; section/scroll use iterations 1 and 3 to match baseline exclusions.

| Viewport | Operation | Final rAF p95, ms | Final layouts | Final layout, ms | Final style, ms | Final paint, ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Phone | Visible profile open | 16.8 | 3 | 12.6 | 13.9 | 19.7 |
| Phone | Profile close | 16.8 | 2 | 1.4 | 12.2 | 5.3 |
| Phone | Share open | 16.8 | 71 | 41.8 | 22.0 | 8.0 |
| Phone | Share close | 16.8 | 13 | 1.9 | 17.9 | 4.6 |
| Phone | People → Posts | 16.8 | 5 | 19.4 | 25.6 | 40.2 |
| Phone | Scroll Posts | 16.8 | 0 | 0.0 | 1.4 | 2.6 |
| Laptop | Visible profile open | 33.4 | 8 | 13.9 | 22.3 | 13.3 |
| Laptop | Profile close | 33.4 | 4 | 12.2 | 14.0 | 7.5 |
| Laptop | Share open | 33.4 | 77 | 57.3 | 34.9 | 12.5 |
| Laptop | Share close | 33.4 | 71 | 34.7 | 20.6 | 7.8 |
| Laptop | People → Posts | 41.7 | 5 | 32.6 | 23.5 | 29.5 |
| Laptop | Scroll Posts | 16.8 | 0 | 0.0 | 1.5 | 1.9 |

The final bounded fix reduces laptop visible-profile opening from baseline 53 layouts/66.9 ms to 8 layouts/13.9 ms, and its measured p95 improves from 50.0 to 33.4 ms. Desktop pane paint totals are approximately 75–92% below baseline across the four operations. Scroll remains free of layout in the measured window, with much lower style work. The target-selection and population differences limit causal claims.

**Desktop animation still does not meet a consistent 60 Hz frame budget in this environment.** Profile close/share p95 remains around 33 ms; section navigation also has scheduling tails and occasional long tasks. Share interactions still cause many layout events despite removal of geometry tweens; counters include independently laid-out subtrees and do not identify their triggers. A next investigation should isolate content-visibility activation, clipping/compositing, shadows and raster/GPU work on representative devices, rather than assume the remaining work is application-language overhead. This bounded change is useful, but the evidence supports reduced rendering cost and faster completion, not a blanket claim that all desktop motion is smooth. No Rust UI rewrite is justified by these findings.

Final source SHA-256: `b3d57d786e011fb6c7d4817c11fdcceb320bb1a343cbfe64bd82bf31204fad7e`.
The separate [reviewed interaction recordings](https://socialhub-ui-demo.vercel.app/proof/index.html)
show phone, laptop and compact web behavior on this source. They were recorded
after the quantitative benchmark; video recording did not run during the final
metrics. Full-suite and deployment evidence lives in
[the validation record](ui-city-motion-validation.json).
