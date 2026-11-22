---
name: verify-component-preview
description: Verify material component appearance, interactions, and responsive behavior in local bare previews before broader UI flows.
---

# Verify component preview

Adapted from OpenMates `.claude/skills/verify-component-preview/SKILL.md` (read
2026-10-19). Retains valid fixtures, URL-only bare capture, focused assertions,
and component-first verification; replaces CI sessions and hosted previews with
SocialHub local Playwright. No backend or authenticated account is required.

Use for new or materially changed visible/interactive components. Reuse existing
fixtures/specs; mechanical edits with unchanged behavior need no new fixture or
test. For Figma work, inspect the target with `figma-reference` first.

1. Identify the changed components needing focused proof. Put a `Component.preview.ts` beside each `Component.tsx` in `frontend/src/lib/components/`. Export a valid default props object and named `variants` for applicable static states. Include required callback props.
2. Navigate to the local `/dev/preview/Component?chrome=0`, using the Playwright-configured base URL. Set every non-default input through URL parameters: `variant`, JSON `props`, `theme`, `background`, and `width`. Example: `/dev/preview/Component?theme=light&background=%23dbeafe&width=390&chrome=0`.
3. Confirm that only the component appears on the requested background. Toolbars, catalogue, breadcrumbs, props editors, status bars, and viewport guides must be absent. Never operate preview controls during proof.
4. Add or reuse the smallest focused spec under `frontend/tests/components/`. The readiness marker can wait for mounting, but assertions must target product content and behavior.
5. Drive relevant hover, focus, keyboard, click, expanded/collapsed, loading, empty, error, and responsive states. Assert controls, icons, labels, geometry, clipping/overflow, and interaction results before proof checkpoints.
6. Run the focused spec once locally (`npx playwright test tests/components/<spec>.spec.ts`); the full `test:components` suite runs in GitHub CI after `git push` (watch it with `scripts/ci-watch.sh`), never on the dev server. Inspect results and fix objective defects before broader route/flow tests. Use phone `390x844` and laptop `1440x900` for the requested UI evidence.
7. Run `pnpm --dir frontend proof` for real interaction video and `.vtt` captions, following `create-demo-video`. Review representative video frames before calling the component visually verified.

Stop progression to broader flows for missing icons, hidden controls, overlap,
clipping, invalid defaults, render errors, broken interactions, or unexplained
responsive differences. Fix and rerun focused verification. Deliver the latest
successful relevant recording per requested component/view, or the latest failed
recording if unresolved; explicitly report missing evidence. Avoid duplicate or
superseded recordings.
