---
description: SocialHub React, TypeScript, styling, preview, and proof conventions
globs:
  - "frontend/**/*.tsx"
  - "frontend/**/*.ts"
  - "frontend/**/*.css"
---

# Frontend conventions

Adapted from OpenMates `.claude/rules/frontend.md` and
`docs/contributing/standards/frontend.md` (read 2026-10-19). SocialHub uses local
Vite checks and Playwright, without OpenMates sessions, backend fixtures,
account slots, deployment hosts, or CI coordination.

- Use React function components and hooks in `.tsx` files. Derive values during rendering; use effects only for external synchronization and clean up subscriptions, timers and animations. Follow hook ordering rules.
- Use strict TypeScript and typed JSX. Define props interfaces; callbacks required for functionality must be required. Use a discriminated union when a capability is conditional.
- Keep local state local, reuse shared components/utilities, and import store APIs through their public modules. Expose shared fixture state through public React subscriptions/hooks.
- Prefer explicit props and callbacks for reusable presentation components so future Remotion compositions can share the product visuals. Keep frame-driven video timing in composition wrappers and rendering tooling separate from the ordinary web bundle; this migration does not add Remotion integration.
- The current app is a UI dummy with local fixtures. TypeScript may implement demo actions and local persistence. Production reusable headless/domain operations, encryption/decryption, authentication/storage policy, sync, reconnect and recovery belong in the shared Rust core through future WASM bindings; do not duplicate them in TypeScript. React owns presentation state, accessibility, animation, navigation and thin browser APIs. No backend or WASM integration is part of the UI migration.
- Use semantic controls with accessible labels, keyboard operation, visible focus, and useful error states. Do not hide defects behind silent fallback content.
- Style mobile first with shared CSS custom properties for surfaces, colors, spacing, and typography. Support light/dark themes; use `rem` for font sizes and keep text inputs at least `1rem`. Use real supplied assets or installed icon libraries; do not invent product branding.
- Every button must cast a drop shadow and have smooth hover and press feedback. Use the shared elevation and transition tokens, including navigation links styled as controls. Preserve positioned transforms and respect reduced-motion preferences.
- Confirm package versions with the package registry before adding dependencies; preserve the lockfile and avoid `latest` or `*` specifications.

For new or materially changed visible components, add/reuse
`frontend/src/lib/components/Component.preview.ts` beside `Component.tsx`.
The default export is a realistic, valid props object; named `variants` hold
different static states. A fixture must supply required callbacks without
authenticated backend actions.

Inspect, test, screenshot, and record only bare previews:
`/dev/preview/Component?chrome=0`. Encode non-default `variant`, JSON `props`,
`theme`, `background`, and `width` in the URL. Never manipulate preview controls
to configure proof. Wait for mounting, then assert the actual component.

Follow `verify-component-preview` before route-level `verify-ui-change`.
Exercise meaningful hover, focus, keyboard, click, loading/empty/error, and
expanded/collapsed states as applicable. Check overlap, clipping, overflow,
icons, readable labels, and working controls. Fix objective defects before
broader flows. Verify cold starts for persistence or navigation fixes when relevant.

Run applicable local commands from the repository root. Component and flow suites run in
GitHub CI after `git push`, never on the dev server (AGENTS.md "Testing and CI"); locally run
at most one targeted spec while debugging:

```bash
pnpm --dir frontend check
pnpm --dir frontend build
pnpm --dir frontend proof
cd frontend && npx playwright test tests/flows/<one>.spec.ts --project=phone   # debugging only
```

Material UI proof uses real Playwright interactions at phone `390x844` and
laptop `1440x900`, toggleable `.vtt` caption sidecars, and brief review of frames
derived from the completed recordings. Report the exact checks run and link the
latest useful successful media (or failed media if unresolved), including any
missing evidence. No local proof requires deployment. Never enable Vercel Turbo
machines or additional-cost build resources.
