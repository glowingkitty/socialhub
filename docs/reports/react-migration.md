# React frontend migration

Updated: 2026-10-24. The approved web stack is React, TypeScript and Vite producing static browser assets. See the [current architecture](../specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24). This replaces the previous Svelte/SvelteKit implementation while preserving the wireframe-derived sections, three palettes, local fixtures, responsive layouts, preview routes and browser proof workflow.

The app remains a UI dummy. TypeScript handles demo data and local fixture actions/persistence. This migration implements no encryption/decryption, production sync/reconnect/recovery, or full shared-core WASM integration. Those reusable production operations belong in Rust and will be reused by browser WASM, native CLI/TUI and native SwiftUI clients. React owns view state, accessibility, animation, navigation and thin browser APIs. Rust backend/workers remain unchanged by the UI migration; no SSR, Next.js, production Node backend or Python tooling is introduced.

## Implementation

The Vite entry point is `frontend/index.html` and `frontend/src/main.tsx`. React renders all 20 reusable components and seven product screens, the component library, bare previews and artboard explorer. The former Svelte source files, runes modules, Kit routes, compiler/checker dependencies and lockfile entries have been removed. Scoped component CSS, existing artwork, palettes and compact layouts are retained.

`frontend/src/lib/router.ts` keeps product sections on the root URL with fragment navigation, browser Back/Forward, legacy-path redirects and independent contextual panes. Native dialog focus behavior and Web Animations preserve the existing interaction patterns and reduced-motion support. Browser-local fixture subscriptions are React-compatible; localStorage keys and fixture schema are preserved so migration does not reset saved examples.

Component fixtures remain beside `Component.tsx` as `Component.preview.ts`; bare proof uses `/dev/preview/<Component>?chrome=0` and URL-selected variants/props. Vite copies `frontend/static/` to the static `frontend/build/` output. Development and browser verification require no deployment. Historical Svelte reports retain their measurements and do not establish React parity or performance.

## Validation evidence

Verified locally against the static Vite build. The full suites were followed by focused reruns after repairs; the detailed [verification summary](../../frontend/test-results/verification-summary.json) preserves counts, commands and source/configuration hashes.

| Check | Result |
| --- | --- |
| `pnpm --dir frontend check` | Passed; strict TypeScript, no errors |
| `pnpm --dir frontend build --logLevel warn` | Passed; static output, no build warnings |
| `pnpm --dir frontend test:components` | 156 passed, 18 existing viewport-specific skips; final production preview/geometry rerun: 69 passed, 13 skips; final motion regression run: 7 passed, 1 desktop-only skip |
| `pnpm --dir frontend test:e2e` | Full run: 67 passed, 19 existing viewport-specific skips; all four repaired profile-edit/reset cases passed final targeted reruns on phone and laptop (71 unique applicable flow cases verified) |
| `pnpm --dir frontend proof` with selected device/resume parameters | Passed; three real recordings with matching source hash and reviewed frame/caption evidence |
| `node frontend/scripts/package-vercel.mjs` | Passed; prepared static output locally, with no deployment or remote build |

Desktop pane motion captures current scrolled geometry through React's pre-mutation snapshot lifecycle and animates visible cards after commit. The added regression verifies opening a profile after scrolling. Profile editing retains an explicit textarea label, profile tabs respond to resetting demo data, and section scroll callbacks are cancelled when navigation supersedes them. Existing interaction assertions were preserved.

Reviewed real Playwright interactions and ordered, bounded WebVTT cues:

- Phone `390x844`, 22.12 s: [recording](../../frontend/static/proof/refinement-phone.mp4), [captions](../../frontend/static/proof/refinement-phone.vtt); 12 representative frames reviewed.
- Laptop `1440x900`, 22.64 s: [recording](../../frontend/static/proof/refinement-laptop.mp4), [captions](../../frontend/static/proof/refinement-laptop.vtt); 12 representative frames reviewed.
- Compact `162x613`, 15.08 s: [recording](../../frontend/static/proof/refinement-compact.mp4), [captions](../../frontend/static/proof/refinement-compact.vtt); 12 frames reviewed, including two checks around the short modal-entry transition.

The [review](../../frontend/static/proof/review-react-migration.json) records timestamps and observations. The [manifest](../../frontend/static/proof/manifest.json) retains source/video/caption hashes and original Playwright video paths. Source hash: `b49b171a4ac23d7ecb12b7d194c42ba8193cb58b525dff3f79f271ee0ac5e240`. Prior recordings/metadata are retained under `frontend/test-results/react-migration/prior-proof/`; original source recordings remain in `frontend/test-results/proof-source/`.

Reviewed frames preserve the established profile/share shapes, overlap and geometry, city grouping, controls, portraits, QR and media, including dark/compact layouts. Saved visual references predate approved city/card/appearance refinements; no new Figma retrieval, exact pixel-fidelity or cross-framework performance claim is made. No unresolved migration defects remain in the tested scenarios. The initial migration was verified locally; the subsequently authorized deployment is recorded below. Production Rust-core browser/Apple bindings remain separate work.

## Authorized deployment, 2026-10-24

The React build is deployed at [socialhub-ui-demo.vercel.app](https://socialhub-ui-demo.vercel.app). Vercel reports production deployment `dpl_FLMUVfm7fBsW14FJ1FJYkpq4k6Eu` as `READY`, with the stable alias assigned, no remote builds and unchanged Basic/fixed resources. Source/configuration hashes were rechecked before packaging; the live HTML, all JavaScript/CSS assets and proof metadata match the local static build. Browser checks confirm React is mounted on phone and laptop.

Live verification passed all seven screens at compact, phone, tablet and desktop widths, including dark mode, noindex headers, robots exclusion and direct routes. All 20 community interaction tests passed against the public alias on phone and laptop; reviewed viewport screenshots show the deployed layout. See the [deployment verification](../../frontend/test-results/react-deployment/verification.json) and [deployment setup](../ui/vercel-setup.md) for detailed evidence. The deployed app remains the same UI dummy, with no production Rust-core integration added.
